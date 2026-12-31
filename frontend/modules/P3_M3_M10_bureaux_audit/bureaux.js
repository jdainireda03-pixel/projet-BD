// Composants DOM autonomes à monter dans le layout de l'application.
const element = (tag, texte) => {
  const node = document.createElement(tag);
  if (texte != null) node.textContent = String(texte);
  return node;
};

const champ = (form, libelle, type, valeur = '') => {
  const label = element('label', libelle + ' ');
  const input = element('input');
  input.type = type;
  input.value = valeur;
  label.append(input);
  form.append(label);
  return input;
};

const bouton = (texte, action) => {
  const b = element('button', texte);
  b.type = 'button';
  b.addEventListener('click', action);
  return b;
};

function client(base) {
  return async (chemin, methode = 'GET', corps) => {
    const reponse = await fetch(base + chemin, { method: methode,
      headers: corps === undefined ? {} : { 'Content-Type': 'application/json' },
      body: corps === undefined ? undefined : JSON.stringify(corps) });
    const donnees = await reponse.json();
    if (!reponse.ok) throw new Error(donnees.erreur || 'Erreur de chargement');
    return donnees;
  };
}

export function afficherBureau(racine, idClub, base = '') {
  const api = client(base);
  const message = element('p');
  message.setAttribute('role', 'status');
  const executer = async action => {
    try { message.textContent = ''; await action(); }
    catch (e) { message.textContent = e.message; }
  };
  const charger = async () => {
    const mandats = await api('/clubs/' + encodeURIComponent(idClub) + '/mandates');
    racine.replaceChildren(element('h2', 'Bureau du club'), message);
    const creation = element('form');
    const debut = champ(creation, 'Début', 'date');
    const fin = champ(creation, 'Fin', 'date');
    const ajouter = element('button', 'Créer un mandat');
    creation.append(ajouter);
    creation.addEventListener('submit', e => {
      e.preventDefault();
      executer(async () => { await api('/clubs/' + encodeURIComponent(idClub) + '/mandates', 'POST',
        { date_debut: debut.value, date_fin: fin.value }); await charger(); });
    });
    racine.append(creation);
    if (!mandats.length) racine.append(element('p', 'Aucun mandat.'));
    for (const m of mandats) {
      const section = element('section');
      section.append(element('h3', m.annee_univ + ' — ' + m.etat));
      section.append(element('p', String(m.date_debut).slice(0, 10) + ' au ' + String(m.date_fin).slice(0, 10)));
      const ouvrir = bouton('Afficher les postes', () => executer(async () => {
        const detail = await api('/mandates/' + m.id_mandat);
        const liste = element('div');
        for (const poste of detail.postes) {
          const titulaire = detail.membres.find(x => x.id_poste === poste.id_poste);
          const ligne = element('div');
          ligne.append(element('p', poste.libelle + ' : ' + (titulaire ? titulaire.prenom + ' ' + titulaire.nom : 'Vacant')));
          if (titulaire?.photo_path) {
            const photo = element('img');
            photo.src = titulaire.photo_path;
            photo.alt = titulaire.prenom + ' ' + titulaire.nom;
            photo.width = 64;
            ligne.append(photo);
          }
          if (m.etat === 'EN_COURS') {
            const form = element('form');
            const etudiant = champ(form, 'Identifiant étudiant', 'number', titulaire?.id_etudiant ?? '');
            etudiant.min = '1'; etudiant.required = true;
            form.append(element('button', titulaire ? 'Changer le titulaire' : 'Affecter'));
            form.addEventListener('submit', e => {
              e.preventDefault();
              executer(async () => { await api('/mandates/' + m.id_mandat + '/members', 'POST',
                { id_poste: poste.id_poste, id_etudiant: Number(etudiant.value) }); await charger(); });
            });
            ligne.append(form);
            if (titulaire) ligne.append(bouton('Retirer', () => executer(async () => {
              await api('/mandates/' + m.id_mandat + '/members/' + poste.id_poste, 'DELETE'); await charger();
            })));
          }
          liste.append(ligne);
        }
        ouvrir.replaceWith(liste);
      }));
      section.append(ouvrir);
      if (m.etat === 'EN_COURS') {
        const form = element('form');
        const d = champ(form, 'Début', 'date', String(m.date_debut).slice(0, 10));
        const f = champ(form, 'Fin', 'date', String(m.date_fin).slice(0, 10));
        form.append(element('button', 'Modifier les dates'));
        form.addEventListener('submit', e => {
          e.preventDefault();
          executer(async () => { await api('/mandates/' + m.id_mandat, 'PATCH',
            { date_debut: d.value, date_fin: f.value }); await charger(); });
        });
        section.append(form, bouton('Annuler le mandat', () => executer(async () => {
          await api('/mandates/' + m.id_mandat, 'DELETE'); await charger();
        })));
      }
      racine.append(section);
    }
  };
  return executer(charger);
}

export function afficherHistorique(racine, base = '') {
  const api = client(base);
  const form = element('form');
  const club = champ(form, 'Club', 'number');
  const annee = champ(form, 'Année', 'number');
  const type = champ(form, 'Type', 'text');
  const message = element('p');
  message.setAttribute('role', 'status');
  const resultat = element('div');
  let lignes = [];
  const charger = async () => {
    try {
      message.textContent = '';
      const params = new URLSearchParams();
      if (club.value) params.set('club', club.value);
      if (annee.value) params.set('annee', annee.value);
      if (type.value) params.set('type', type.value);
      lignes = await api('/history/activities?' + params);
      resultat.replaceChildren();
      const table = element('table');
      const entete = element('tr');
      const colonnes = ['club_nom', 'titre', 'type', 'annee', 'etat', 'participants'];
      for (const col of colonnes) entete.append(element('th', col));
      table.append(entete);
      for (const ligne of lignes) {
        const tr = element('tr');
        for (const col of colonnes) tr.append(element('td', ligne[col] ?? ''));
        table.append(tr);
      }
      resultat.append(table);
    } catch (e) { message.textContent = e.message; }
  };
  const exporter = () => {
    const cols = ['club_nom', 'titre', 'type', 'annee', 'etat', 'participants'];
    const cellule = v => '"' + String(v ?? '').replace(/"/g, '""') + '"';
    const csv = [cols, ...lignes.map(l => cols.map(c => l[c]))].map(l => l.map(cellule).join(',')).join('\r\n');
    const url = URL.createObjectURL(new Blob(['\uFEFF', csv], { type: 'text/csv;charset=utf-8' }));
    const lien = element('a'); lien.href = url; lien.download = 'historique-activites.csv'; lien.click();
    URL.revokeObjectURL(url);
  };
  form.append(element('button', 'Filtrer'), bouton('Exporter CSV', exporter));
  form.addEventListener('submit', e => { e.preventDefault(); charger(); });
  racine.replaceChildren(element('h2', 'Historique des activités'), form, message, resultat);
  return charger();
}

export function afficherHistoriqueBureaux(racine, base = '') {
  const api = client(base);
  const form = element('form');
  const club = champ(form, 'Club', 'number');
  const message = element('p');
  const resultat = element('div');
  const charger = async () => {
    try {
      message.textContent = '';
      const lignes = await api('/history/bureaux' + (club.value ? '?club=' + encodeURIComponent(club.value) : ''));
      const table = element('table');
      const colonnes = ['club_nom', 'annee_univ', 'poste', 'prenom', 'nom', 'etat'];
      const entete = element('tr');
      for (const col of colonnes) entete.append(element('th', col));
      table.append(entete);
      for (const ligne of lignes) {
        const tr = element('tr');
        for (const col of colonnes) tr.append(element('td', ligne[col] ?? ''));
        table.append(tr);
      }
      resultat.replaceChildren(table);
    } catch (e) { message.textContent = e.message; }
  };
  form.append(element('button', 'Filtrer'));
  form.addEventListener('submit', e => { e.preventDefault(); charger(); });
  racine.replaceChildren(element('h2', 'Historique des bureaux'), form, message, resultat);
  return charger();
}
