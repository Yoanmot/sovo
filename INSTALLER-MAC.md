# Installer Sovo sur ton Mac

Sovo, c'est de la dictée vocale qui tourne entièrement sur ton Mac. Tu maintiens la touche Fn, tu parles, tu relâches : le texte s'écrit là où se trouve ton curseur (mail, WhatsApp Web, Notion, n'importe où). Rien ne part sur Internet.

**Avant de commencer, vérifie deux choses :**
- Ton Mac a une puce Apple (M1, M2, M3, M4). Menu Pomme > À propos de ce Mac, ligne « Puce ».
- Tu as environ 2 Go de libre (le modèle de transcription pèse 1,5 Go).

## 1. Installer

1. Double-clique sur `Sovo-Mac.zip` pour le décompresser.
2. Glisse `Sovo.app` dans le dossier **Applications**.
3. Double-clique sur Sovo. macOS va dire qu'il ne peut pas vérifier l'app (elle ne passe pas par l'App Store). Clique sur **Terminé**.
4. Ouvre **Réglages Système > Confidentialité et sécurité**, descends tout en bas : à côté de « Sovo a été bloqué », clique **Ouvrir quand même**, puis confirme avec ton mot de passe.

## 2. Suivre la fenêtre « Bienvenue dans Sovo »

Au premier lancement, Sovo ouvre une fenêtre avec tout ce qu'il lui faut. Chaque ligne a son bouton et passe au vert toute seule dès que c'est bon :

- **Micro**, **Accessibilité** et **Surveillance de l'entrée** : clique sur le bouton, active Sovo dans le réglage qui s'ouvre. Si le Mac propose de quitter et rouvrir Sovo, accepte : la fenêtre revient.
- **Touche Fn** : dans Clavier, « Appuyer sur la touche 🌐 pour » > **Ne rien faire**.
- **Modèle de transcription** : Sovo le télécharge (1,5 Go) puis le prépare pour ta puce. La première fois, compte 5 à 10 minutes. Ensuite c'est instantané, même sans Internet.
- **Essai** : quand tout est vert, maintiens Fn, dis une phrase, relâche. Le texte s'écrit dans la fenêtre : c'est prêt.

Tu as fermé la fenêtre trop tôt ? Icône Sovo en haut de l'écran > **Guide d'installation**.

## 3. Utiliser

- **Maintiens Fn**, parle, **relâche**. Une petite pilule noire apparaît en bas de l'écran pendant que tu parles, puis un rond qui tourne pendant la transcription.
- Le texte se colle là où est ton curseur.
- Sovo écoute toujours le micro du Mac, même si tu as un casque ou des AirPods connectés. Tu peux changer ça dans les réglages.
- Sovo se lance tout seul quand tu allumes ton Mac. Tu n'as plus à t'en occuper.
- Dans les réglages (icône Sovo > Paramètres) : langue, modèle (Medium plus précis, Small plus rapide), lancement au démarrage, pilule on/off, micro.

## Ça coince ?

Ouvre l'app **Terminal**, colle cette ligne et appuie sur Entrée :

```
curl -fsSL https://raw.githubusercontent.com/Yoanmot/sovo/main/diagnostic-mac.sh | bash
```

Elle installe la dernière version, vérifie tout, t'ouvre les bons réglages et fait un essai avec toi. S'il reste un souci, elle copie un rapport : colle-le dans ton message.
