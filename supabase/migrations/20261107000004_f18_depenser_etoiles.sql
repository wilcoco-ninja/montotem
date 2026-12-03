-- ============================================================================
-- 20261107000004 — COFFRES D'ÉTOILES : RPC depenser_etoiles (conversion F-18)
-- ============================================================================
-- Conversion versionnée de supabase/scripts/F-18_coffres_etoiles.sql. La
-- fonction est appelée par l'app (lib/features/fun/data/fun_service.dart) mais
-- n'existait dans aucune migration. Idempotent.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.depenser_etoiles(p_cout integer DEFAULT 15)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid       uuid := auth.uid();
  v_solde     integer;
  v_new_solde integer;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'NON_CONNECTE' USING ERRCODE = '28000';
  END IF;

  IF p_cout IS NULL OR p_cout < 1 OR p_cout > 100 THEN
    RAISE EXCEPTION 'COUT_INVALIDE' USING ERRCODE = '22023';
  END IF;

  SELECT star_points INTO v_solde
    FROM public.profiles
   WHERE id = v_uid;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'PROFIL_INTROUVABLE' USING ERRCODE = 'P0001';
  END IF;

  IF v_solde < p_cout THEN
    RAISE EXCEPTION 'ETOILES_INSUFISANTES' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.profiles
     SET star_points = star_points - p_cout,
         updated_at  = now()
   WHERE id = v_uid
   RETURNING star_points INTO v_new_solde;

  INSERT INTO public.star_points_ledger (client_id, delta, reason)
  VALUES (v_uid, -p_cout, 'coffre');

  RETURN v_new_solde;
END;
$$;

-- Seuls les utilisateurs connectés peuvent dépenser leurs étoiles.
REVOKE EXECUTE ON FUNCTION public.depenser_etoiles(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.depenser_etoiles(integer) TO authenticated;
