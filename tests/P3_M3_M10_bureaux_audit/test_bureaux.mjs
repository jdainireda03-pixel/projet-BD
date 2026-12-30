import test from 'node:test';
import assert from 'node:assert/strict';
import { monterBureaux, archiverActivites } from '../../backend/modules/P3_M3_M10_bureaux_audit/bureaux.mjs';

function application(reponses = []) {
  const routes = new Map();
  const appels = [];
  const router = Object.fromEntries(['get', 'post', 'patch', 'delete'].map(m =>
    [m, (chemin, fn) => routes.set(m + ' ' + chemin, fn)]));
  const pool = { query: async (sql, valeurs) => {
    appels.push({ sql, valeurs });
    const resultat = reponses.shift();
    if (resultat instanceof Error) throw resultat;
    return { rows: resultat ?? [] };
  } };
  monterBureaux(router, pool);
  const appeler = async (cle, req = {}) => {
    let statut, corps;
    const res = { status(n) { statut = n; return this; }, json(v) { corps = v; } };
    await routes.get(cle)(req, res);
    return { statut, corps };
  };
  return { appeler, appels, pool, routes };
}

test('création du mandat par la procédure', async () => {
  const app = application([[{ p_id_mandat: 7 }]]);
  const r = await app.appeler('post /clubs/:id/mandates', {
    params: { id: '2' }, body: { date_debut: '2026-09-01', date_fin: '2027-08-31' }
  });
  assert.deepEqual(r, { statut: 201, corps: { id_mandat: 7 } });
  assert.deepEqual(app.appels[0].valeurs, [2, '2026-09-01', '2027-08-31']);
});

test('identifiant invalide et mandat absent', async () => {
  const app = application();
  assert.equal((await app.appeler('get /mandates/:id', { params: { id: 'abc' } })).statut, 400);
  assert.equal((await app.appeler('get /mandates/:id', { params: { id: '4' } })).statut, 404);
  assert.equal(app.appels.length, 1);
});

test('filtrage de l’historique', async () => {
  const app = application([[{ titre: 'Forum' }]]);
  const r = await app.appeler('get /history/activities', { query: { club: '3', annee: '2025', type: 'Forum' } });
  assert.equal(r.statut, 200);
  assert.deepEqual(app.appels[0].valeurs, [3, 2025, 'Forum']);
});

test('rejet métier et archivage annuel', async () => {
  const erreur = Object.assign(new Error('Adhésion absente'), { code: '23514' });
  const app = application([erreur, []]);
  const r = await app.appeler('post /mandates/:id/members', {
    params: { id: '1' }, body: { id_poste: 2, id_etudiant: 3 }
  });
  assert.equal(r.statut, 422);
  await archiverActivites(app.pool, '2025');
  assert.deepEqual(app.appels[1].valeurs, [2025]);
});
