# GlyphKeys

Séquences compose sur Windows avec AutoHotkey v2. Shift + Verr. Maj, puis une
courte séquence au clavier insère un emoji, un symbole ou un texte prédéfini,
comme un clavier compose X11.

## Utilisation

- `Shift + Verr. Maj` démarre le mode compose. `Verr. Maj` seul conserve son
  comportement normal de verrouillage.
- Tapez la séquence : `mh` insère ❤️, `->` insère `→`. Rien ne part vers
  l'application avant la validation.
- `?` en mode compose ouvre un sélecteur avec recherche : flèches pour
  naviguer, Entrée pour insérer, Échap pour fermer.
- Séquences préfixées : `me` (🙄) et `mey` (👀) coexistent. La plus longue est
  retenue si tapée en entier, la courte part après le délai d'inactivité.
- L'indicateur en bas à droite affiche la saisie en cours et les candidats
  possibles, triés par fréquence d'utilisation.

## Séquences

Fichier `sequences.json`, à côté du script ou de l'exécutable :

```json
[
  { "seq": "mh", "out": "❤️", "hint": "heart" },
  { "seq": "->", "out": "→", "hint": "flèche droite" }
]
```

- `seq` : séquence tapée (insensible à la casse).
- `out` : texte inséré, échappements `\n`, `\t`, `\"`, `\\` acceptés.
- `hint` : mot-clé pour la recherche dans le sélecteur.

Le fichier est relu automatiquement à chaque modification, sans redémarrage.
Une fois le script compilé, le JSON embarqué est extrait au premier lancement
s'il manque à côté de l'exécutable.

## Éditeur

Icône tray → « Éditer les séquences… » : liste, ajout, modification,
suppression. Chaque changement est enregistré immédiatement dans
`sequences.json`, et la version précédente est copiée dans
`sequences.json.bak` avant chaque réécriture.

## Statistiques d'utilisation

Chaque insertion incrémente un compteur dans `usage.json`. Le sélecteur trie
les résultats par fréquence décroissante. Le fichier est écrit quelques
secondes après la dernière insertion, et à la fermeture du script.

## Installation

1. Installer [AutoHotkey v2](https://www.autohotkey.com).
2. Lancer `GlyphKeys.ahk`. Le raccourci de démarrage est créé
   automatiquement ; il se retire via le menu tray.

## Fichiers

| Fichier | Rôle |
|---|---|
| `GlyphKeys.ahk` | le script |
| `sequences.json` | les séquences (éditeur ou édition manuelle) |
| `usage.json` | compteurs d'utilisation (généré, ignoré par git) |
| `sequences.json.bak` | sauvegarde avant réécriture (ignoré par git) |
