// P3 : routes métier à monter sur un routeur compatible Express et un pool PostgreSQL.
const entier = valeur => {
  const n = Number(valeur);
  if (!Number.isSafeInteger(n) || n < 1) throw Object.assign(new Error('Identifiant invalide'), { statut: 400 });
  return n;
};

const date = valeur => {
  if (typeof valeur !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(valeur)) {
    throw Object.assign(new Error('Date attendue au format AAAA-MM-JJ'), { statut: 400 });
  }
  return valeur;
};

const route = traitement => async (req, res) => {
  try {
    const resultat = await traitement(req);
    res.status(resultat.statut ?? 200).json(resultat.corps);
  } catch (err) {
    const statut = err.statut ?? ({ '23505': 409, '23P01': 409, '23514': 422,
      '23503': 422, '22007': 400, '22008': 400, 'P0002': 404 }[err.code] ?? 500);
    res.status(statut).json({ erreur: statut === 500 ? 'Erreur interne' : err.message });
  }
};

const absent = () => Object.assign(new Error('Élément introuvable'), { statut: 404 });

// L'appelant fournit le pool et le routeur de l'application hôte.
export function monterBureaux(router, pool) {
  router.get('/clubs/:id/mandates', route(async req => {
    const { rows } = await pool.query(`SELECT *, date_debut::text AS date_debut, date_fin::text AS date_fin FROM mandat WHERE id_club = $1
      ORDER BY date_debut DESC, id_mandat DESC`, [entier(req.params.id)]);
    return { corps: rows };
  }));

  router.post('/clubs/:id/mandates', route(async req => {
    const { date_debut, date_fin } = req.body ?? {};
    const { rows } = await pool.query('CALL sp_ouvrir_mandat($1, $2, $3, NULL)',
      [entier(req.params.id), date(date_debut), date(date_fin)]);
    return { statut: 201, corps: { id_mandat: rows[0].p_id_mandat } };
  }));

  router.get('/mandates/:id', route(async req => {
    const id = entier(req.params.id);
    const mandat = await pool.query(`SELECT *, date_debut::text AS date_debut, date_fin::text AS date_fin
      FROM mandat WHERE id_mandat = $1`, [id]);
    if (!mandat.rows.length) throw absent();
    const membres = await pool.query(`SELECT * FROM v_historique_bureaux
      WHERE id_mandat = $1 ORDER BY ordre`, [id]);
    const postes = await pool.query('SELECT * FROM poste ORDER BY ordre, id_poste');
    return { corps: { ...mandat.rows[0], membres: membres.rows, postes: postes.rows } };
  }));

  router.patch('/mandates/:id', route(async req => {
    const { date_debut, date_fin } = req.body ?? {};
    const { rows } = await pool.query(`UPDATE mandat SET date_debut = $2, date_fin = $3,
      annee_univ = to_char($2::date, 'YYYY') || '-' || (extract(year FROM $2::date)::integer + 1)::text
      WHERE id_mandat = $1 AND etat = 'EN_COURS' RETURNING *`,
    [entier(req.params.id), date(date_debut), date(date_fin)]);
    if (!rows.length) throw absent();
    return { corps: rows[0] };
  }));

  router.delete('/mandates/:id', route(async req => {
    const { rows } = await pool.query(`UPDATE mandat SET etat = 'ANNULE'
      WHERE id_mandat = $1 AND etat = 'EN_COURS' RETURNING *`, [entier(req.params.id)]);
    if (!rows.length) throw absent();
    return { corps: rows[0] };
  }));

  router.post('/mandates/:id/members', route(async req => {
    const { id_poste, id_etudiant } = req.body ?? {};
    const { rows } = await pool.query(`INSERT INTO bureau_membre (id_mandat, id_poste, id_etudiant)
      SELECT id_mandat, $2, $3 FROM mandat WHERE id_mandat = $1 AND etat = 'EN_COURS'
      ON CONFLICT (id_mandat, id_poste)
      DO UPDATE SET id_etudiant = EXCLUDED.id_etudiant RETURNING *`,
    [entier(req.params.id), entier(id_poste), entier(id_etudiant)]);
    if (!rows.length) throw absent();
    return { statut: 201, corps: rows[0] };
  }));

  router.delete('/mandates/:id/members/:poste', route(async req => {
    const { rows } = await pool.query(`DELETE FROM bureau_membre bm USING mandat m
      WHERE bm.id_mandat = m.id_mandat AND m.etat = 'EN_COURS'
      AND bm.id_mandat = $1 AND bm.id_poste = $2 RETURNING bm.*`, [entier(req.params.id), entier(req.params.poste)]);
    if (!rows.length) throw absent();
    return { corps: rows[0] };
  }));

  router.get('/history/bureaux', route(async req => {
    const club = req.query.club ? entier(req.query.club) : null;
    const { rows } = await pool.query(`SELECT * FROM v_historique_bureaux
      WHERE ($1::integer IS NULL OR id_club = $1) ORDER BY date_debut DESC, ordre`, [club]);
    return { corps: rows };
  }));

  router.get('/history/activities', route(async req => {
    const club = req.query.club ? entier(req.query.club) : null;
    const annee = req.query.annee ? entier(req.query.annee) : null;
    const type = req.query.type || null;
    const { rows } = await pool.query(`SELECT * FROM v_historique_activites
      WHERE ($1::integer IS NULL OR id_club = $1) AND ($2::integer IS NULL OR annee = $2)
      AND ($3::text IS NULL OR type = $3) ORDER BY date_debut DESC, id_activite DESC`, [club, annee, type]);
    return { corps: rows };
  }));
}

// Opération métier utilisée par le traitement annuel de l'application hôte.
export async function archiverActivites(pool, annee) {
  const n = entier(annee);
  await pool.query('CALL sp_archiver_activites($1)', [n]);
}
