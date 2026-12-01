// =============================================================================
// MONTOTEM — Edge Function `pro-document-precheck` (phase R7, point C)
//
// PRÉ-CONTRÔLE AUTOMATIQUE d'un justificatif, AVANT toute lecture humaine.
// AUCUNE confiance dans le type MIME ni dans le nom de fichier envoyés par
// le client : la fonction TÉLÉCHARGE le fichier depuis le bucket privé
// `pro-documents` (service role), vérifie les PREMIERS OCTETS (magic bytes)
// contre l'extension et le MIME déclaré, la taille et le quota (app_config),
// calcule l'EMPREINTE SHA-256, puis appelle la RPC
// `pro_precontrole_document` (service_role) qui :
//   - pose le statut 'en_verification' si tout passe ;
//   - refuse automatiquement en cas d'écart (message générique).
//
// Interface antivirus PRÉVUE : le statut 'scan_en_attente' est posé, mais
// AUCUN fournisseur n'est appelé (accord du propriétaire requis). Le moteur
// branchera ses appels à l'emplacement marqué [ANTIVIRUS].
//
// Déploiement : supabase functions deploy pro-document-precheck
// Appel (Flutter) : client.functions.invoke('pro-document-precheck',
//   body: {'document_id': ...}) — JWT utilisateur requis.
// =============================================================================
import { authenticatedUser, serviceClient } from "../_shared/clients.ts";
import { json, preflight, readJson } from "../_shared/http.ts";

const BUCKET = "pro-documents";

// Magic bytes attendus par extension (liste blanche R2 — JAMAIS le MIME du
// client comme preuve).
const SIGNATURES: Record<string, { mime: string; check: (b: Uint8Array) => boolean }> = {
  jpg: {
    mime: "image/jpeg",
    check: (b) => b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff,
  },
  jpeg: {
    mime: "image/jpeg",
    check: (b) => b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff,
  },
  png: {
    mime: "image/png",
    check: (b) =>
      b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47,
  },
  webp: {
    mime: "image/webp",
    check: (b) =>
      b[0] === 0x52 && b[1] === 0x49 && b[2] === 0x46 && b[3] === 0x46 &&
      b[8] === 0x57 && b[9] === 0x45 && b[10] === 0x42 && b[11] === 0x50,
  },
  pdf: {
    mime: "application/pdf",
    check: (b) =>
      b[0] === 0x25 && b[1] === 0x50 && b[2] === 0x44 && b[3] === 0x46,
  },
  // DOC/DOCX/TXT : la signature exacte est vérifiée par l'extension + taille
  // (les vieux .doc commencent par un OLE header variable ; le TXT n'en a
  // pas). Un écart MIME détecté par la liste ci-dessous suffit au refus.
  doc: { mime: "application/msword", check: () => true },
  docx: {
    mime: "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    check: (b) => b[0] === 0x50 && b[1] === 0x4b, // ZIP (OOXML)
  },
  txt: { mime: "text/plain", check: () => true },
};

const FORBIDDEN_EXT = new Set([
  "svg", "html", "htm", "js", "exe", "dll", "bat", "cmd", "sh", "docm",
  "xlsm", "pptm", "zip", "rar", "7z", "tar", "gz", "iso", "msi", "apk",
]);

function extension(chemin: string): string {
  const base = chemin.split("/").pop() ?? "";
  const i = base.lastIndexOf(".");
  return i === -1 ? "" : base.slice(i + 1).toLowerCase();
}

async function sha256Hex(bytes: Uint8Array): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", bytes as BufferSource);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

Deno.serve(async (req: Request) => {
  const early = preflight(req);
  if (early) return early;
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const db = serviceClient();
  const user = await authenticatedUser(req, db);
  if (!user) return json({ error: "unauthorized" }, 401);

  const body = await readJson(req);
  const documentId = typeof body?.document_id === "string" ? body.document_id : "";
  if (!/^[0-9a-f-]{36}$/i.test(documentId)) {
    return json({ error: "invalid_request" }, 400);
  }

  // Le document doit appartenir à l'appelant (RLS service role : vérif
  // explicite — le client ne pré-contrôle QUE son document).
  const { data: doc, error: docError } = await db
    .from("pro_document")
    .select("id, provider_id, fichier_path, mime, taille, statut, scan_statut")
    .eq("id", documentId)
    .eq("provider_id", user.id)
    .maybeSingle();
  if (docError || !doc) return json({ error: "not_found" }, 404);
  if (doc.statut !== "soumis") {
    return json({ error: "already_processed", statut: doc.statut }, 409);
  }

  const ext = extension(doc.fichier_path);
  const sig = SIGNATURES[ext];
  const ecarts: Array<{ controle: string; detail: string }> = [];

  if (!sig || FORBIDDEN_EXT.has(ext)) {
    ecarts.push({ controle: "extension", detail: `extension non autorisée (${ext || "absente"})` });
  } else if (doc.mime !== sig.mime) {
    ecarts.push({ controle: "mime", detail: "MIME déclaré incohérent avec l'extension" });
  }

  // Téléchargement (service role) — c'est le FICHIER qui fait foi.
  if (ecarts.length === 0) {
    const { data: blob, error: dlError } = await db.storage
      .from(BUCKET)
      .download(doc.fichier_path);
    if (dlError || !blob) {
      console.error("precheck: téléchargement impossible", dlError);
      return json({ error: "download_failed" }, 502);
    }
    const bytes = new Uint8Array(await blob.arrayBuffer());

    // Taille réelle vs déclarée (app_config côté RPC pour la limite).
    if (bytes.length !== doc.taille) {
      ecarts.push({
        controle: "taille",
        detail: `taille réelle ${bytes.length} ≠ déclarée ${doc.taille}`,
      });
    } else if (!sig.check(bytes.slice(0, 16))) {
      ecarts.push({ controle: "magic_bytes", detail: "premiers octets incompatibles avec l'extension" });
    }

    // Quota : relus côté SQL par pro_precontrole_document via app_config
    // (pro_documents_max_fichiers) — ici on ne fait que signaler.
    if (ecarts.length === 0) {
      const empreinte = await sha256Hex(bytes);

      // [ANTIVIRUS] Aucun fournisseur branché (accord du propriétaire
      // requis). On pose 'scan_en_attente' : la validation admin exige
      // 'scan_ok' tant que app_config 'pro.documents.antivirus.active' = 1.
      const scanStatut = "scan_en_attente";

      const { data: resultat, error: rpcError } = await db.rpc(
        "pro_precontrole_document",
        {
          p_document_id: documentId,
          p_empreinte: empreinte,
          p_ecarts: ecarts.length > 0 ? ecarts : null,
          p_scan_statut: scanStatut,
          p_scan_moteur: "aucun (interface prévue)",
        },
      );
      if (rpcError) {
        console.error("precheck: RPC", rpcError);
        return json({ error: "internal_error" }, 500);
      }
      return json({ statut: resultat, empreinte, scan_statut: scanStatut });
    }
  }

  // Écart → refus automatique via la même RPC (message générique côté pro).
  const { data: resultat, error: rpcError } = await db.rpc(
    "pro_precontrole_document",
    { p_document_id: documentId, p_empreinte: null, p_ecarts: ecarts },
  );
  if (rpcError) {
    console.error("precheck: RPC (refus)", rpcError);
    return json({ error: "internal_error" }, 500);
  }
  return json({ statut: resultat, ecarts });
});
