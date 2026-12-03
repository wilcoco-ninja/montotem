<script lang="ts">
	const sections: { titre: string; paragraphes: string[] }[] = [
		{
			titre: '1. Qui traite vos données ?',
			paragraphes: [
				"MonTotem est un service d'assistance et de dépannage routier qui met en relation des usagers (clients, conducteurs) et des prestataires (dépanneurs, réparateurs). Les données à caractère personnel décrites dans la présente politique sont traitées par MonTotem, responsable du traitement, conformément à la loi n° 2017-20 du 20 avril 2018 portant code du numérique en République du Bénin et sous le contrôle de l'APDP (Autorité de Protection des Données à caractère Personnel)."
			]
		},
		{
			titre: '2. Quelles données sont traitées ?',
			paragraphes: [
				'Compte : e-mail ou numéro de téléphone, mot de passe (jamais lisible), nom et prénom ou pseudo, photo de profil.',
				'Localisation : position approximative pour la carte et le matching, position précise pendant une course ou une mission de dépannage (jamais en arrière-plan sans suivi actif).',
				"Dossiers prestataires : documents d'identité et justificatifs (KYC), compétences, comptes de réception Mobile Money. Ces documents sont stockés chiffrés, ne sont jamais publics et ne sont consultables que par leur propriétaire et les administrateurs habilités.",
				'Paiements : références de transaction, montants et statuts des recharges et commissions. Aucun code PIN ni numéro de carte ne transite par MonTotem — les paiements sont traités par des prestataires agréés (Mobile Money, passerelles certifiées).',
				"Technique : jetons de notification, type d'appareil, journaux de sécurité. Aucune donnée personnelle n'est écrite dans les journaux applicatifs (ils sont masqués et désactivés en production)."
			]
		},
		{
			titre: '3. Pourquoi ces données ?',
			paragraphes: [
				'Exécuter le service : créer votre compte, vous authentifier, trouver le prestataire le plus proche, suivre la course ou la mission, vous notifier.',
				'Sécuriser la plateforme : vérification des prestataires (KYC), prévention de la fraude, sécurité des transactions financières (obligation légale).',
				'Améliorer le service : statistiques agrégées, sans identification individuelle.',
				"Aucune donnée n'est vendue, louée ou cédée à des tiers à des fins publicitaires. Aucun traceur publicitaire n'est intégré à l'application."
			]
		},
		{
			titre: '4. Combien de temps ?',
			paragraphes: [
				"Les données de compte sont conservées tant que le compte est actif. Après suppression de compte : les données d'identification (nom, contact, photo) sont effacées ou anonymisées ; les pièces relatives aux transactions et au grand livre financier sont conservées au titre des obligations comptables, sous forme non rattachable à votre identité."
			]
		},
		{
			titre: '5. Vos droits',
			paragraphes: [
				"Accès, rectification, opposition et effacement : depuis l'application (Compte) ou en écrivant à l'équipe MonTotem via les canaux de contact officiels publiés sur le site.",
				"Suppression du compte : Menu Compte → « Supprimer mon compte ». L'opération est définitive : profil anonymisé, notifications et jetons purgés, sessions révoquées.",
				"Vous pouvez également saisir l'APDP pour toute réclamation relative à la protection de vos données personnelles."
			]
		},
		{
			titre: '6. Sécurité',
			paragraphes: [
				"Chiffrement en transit (HTTPS uniquement), sessions et jetons stockés dans l'enclave sécurisée de l'appareil, contrôles d'accès serveur par rôle (RLS), écritures financières réservées aux fonctions serveur, protection des écrans sensibles (documents KYC, portefeuille) contre la capture d'écran. Les sauvegardes système de l'appareil n'incluent pas les données de l'application."
			]
		},
		{
			titre: '7. Mineurs',
			paragraphes: [
				"Le service n'est pas destiné aux personnes de moins de 18 ans ; aucun compte n'est créé volontairement pour un mineur."
			]
		}
	];
</script>

<svelte:head>
	<title>MonTotem — Politique de confidentialité</title>
	<meta
		name="description"
		content="Politique de confidentialité de MonTotem : données traitées, finalités, durées de conservation, vos droits (loi n° 2017-20, APDP Bénin)."
	/>
</svelte:head>

<main>
	<h1>Politique de confidentialité</h1>
	<p class="maj">Dernière mise à jour : novembre 2026</p>
	{#each sections as s (s.titre)}
		<section>
			<h2>{s.titre}</h2>
			{#each s.paragraphes as p (p)}
				<p>{p}</p>
			{/each}
		</section>
	{/each}
</main>

<style>
	main {
		max-width: 44rem;
		margin: 0 auto;
		padding: 2.5rem 1.25rem 3rem;
		font-family: system-ui, -apple-system, 'Segoe UI', sans-serif;
		color: #1c1c1e;
		line-height: 1.6;
	}
	h1 {
		font-size: 1.75rem;
		margin-bottom: 0.25rem;
	}
	.maj {
		color: #6b6b70;
		font-size: 0.85rem;
		margin-top: 0;
	}
	h2 {
		font-size: 1.15rem;
		margin-top: 2rem;
	}
	p {
		font-size: 0.95rem;
	}
</style>
