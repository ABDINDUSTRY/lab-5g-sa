# Lab 5G SA : un cœur de réseau 5G réparti sur trois machines virtuelles

Dans ce lab, j'ai déployé un **réseau 5G Standalone complet** avec des logiciels open source, réparti sur trois machines virtuelles comme chez un opérateur : le **plan de contrôle**, le **plan usager** et l'**accès radio**. Un téléphone simulé s'y enregistre, ouvre une session et navigue sur Internet. Une batterie de **20 tests automatisés**, lancés depuis l'extérieur comme le ferait un runner de CI, vérifie chaque couche du réseau.

![Les 20 tests passent](docs/images/12-tests.jpg)

**Technologies** : Open5GS (cœur 5G), UERANSIM (antenne et téléphone simulés), MongoDB, Multipass (VM Ubuntu 22.04 sur Mac Apple Silicon), Bash, Python/pytest, tcpdump, Wireshark.

---

## Sommaire

1. [Pourquoi ce lab](#1-pourquoi-ce-lab)
2. [Architecture](#2-architecture)
3. [Déroulé du lab, étape par étape](#3-déroulé-du-lab-étape-par-étape)
4. [Observer ce qui circule sur le réseau](#4-observer-ce-qui-circule-sur-le-réseau)
5. [Tests automatisés et non-régression](#5-tests-automatisés-et-non-régression)
6. [Erreurs rencontrées et points de vigilance](#6-erreurs-rencontrées-et-points-de-vigilance)
7. [Reproduire le lab](#7-reproduire-le-lab)
8. [Ce que j'ai appris, limites et suite](#8-ce-que-jai-appris-limites-et-suite)

---

## 1. Pourquoi ce lab

Je voulais comprendre concrètement comment fonctionne un cœur de réseau 5G SA, et comment on peut **valider automatiquement** qu'un service réseau fonctionne de bout en bout. Plutôt que de lire la norme, j'ai choisi de construire le réseau, de le casser et de le tester.

Objectifs :

- séparer le plan de contrôle et le plan usager sur des machines différentes, comme en production ;
- comprendre les interfaces 3GPP (N2, N3, N4, N6) en les voyant passer sur le réseau ;
- écrire des tests fonctionnels, non fonctionnels et de sécurité, rangés par couche, pour localiser une panne d'un coup d'œil.

## 2. Architecture

```mermaid
flowchart LR
    subgraph RAN["ran5g · accès radio"]
        UE["UE<br/>téléphone simulé<br/>(uesimtun0)"]
        GNB["gNB<br/>antenne simulée"]
        UE -. radio simulée .- GNB
    end

    subgraph CP["cp5g · plan de contrôle"]
        AMF["AMF"]
        SMF["SMF"]
        OTHERS["NRF · SCP · AUSF · UDM<br/>UDR · PCF · NSSF · BSF"]
        DB[("MongoDB<br/>abonnés")]
        OTHERS --- DB
    end

    subgraph UP["up5g · plan usager"]
        UPF["UPF"]
        NAT["ogstun + NAT"]
        UPF --> NAT
    end

    INTERNET(("Internet"))

    GNB -- "N2 · NGAP (SCTP 38412)" --> AMF
    SMF -- "N4 · PFCP (UDP 8805)" --> UPF
    GNB == "N3 · GTP-U (UDP 2152)" ==> UPF
    NAT == "N6" ==> INTERNET
```

| VM | Rôle | Ce qui tourne dessus | Équivalent chez un opérateur |
| --- | --- | --- | --- |
| `cp5g` | Plan de contrôle | AMF, SMF, NRF, SCP, AUSF, UDM, UDR, PCF, NSSF, BSF + MongoDB | Centre de données central |
| `up5g` | Plan usager | UPF, interface `ogstun`, NAT | UPF régionaux ou proches des clients (edge) |
| `ran5g` | Accès radio | gNB et UE simulés par UERANSIM | Sites d'antennes et vrais téléphones |
| Mac | Lanceur de tests | pytest via `multipass exec` | Runner de CI |

| Lien | Entre | Protocole | Rôle |
| --- | --- | --- | --- |
| **N2** | Antenne ↔ AMF | NGAP sur SCTP, port 38412 | Signalisation : enregistrement, demandes de session |
| **N4** | SMF ↔ UPF | PFCP sur UDP, port 8805 | Le SMF donne ses ordres à l'UPF |
| **N3** | Antenne ↔ UPF | GTP-U sur UDP, port 2152 | Tunnel qui transporte les données de l'utilisateur |
| **N6** | UPF ↔ Internet | IP + NAT | Sortie vers Internet |

Le point clé : la signalisation passe par le plan de contrôle, mais **les données de l'utilisateur ne passent jamais par `cp5g`**. Elles vont directement de l'antenne à l'UPF.

## 3. Déroulé du lab, étape par étape

### 3.1 Les trois machines

Un script crée les trois VM avec Multipass, leur partage le dossier du lab et écrit leurs adresses dans `ips.env`. Tous les autres scripts lisent ce fichier.

![Les trois VM et leurs adresses](docs/images/01-vms.jpg)

### 3.2 Le plan de contrôle (`cp5g`)

J'ai installé uniquement les dix fonctions du plan de contrôle (pas l'UPF). Chacune tourne comme un service Linux. L'AMF écoute les antennes sur l'adresse réseau de la VM (port 38412, SCTP) et le SMF écoute l'UPF (port 8805, UDP).

![Les fonctions du plan de contrôle et leurs ports](docs/images/02-plan-controle.jpg)

Par défaut, Open5GS est prévu pour tourner sur une seule machine : chaque fonction écoute sur une adresse interne (`127.0.0.x`). J'ai donc modifié trois adresses : l'AMF et le SMF écoutent sur l'IP de `cp5g`, et le SMF sait où joindre l'UPF, sur `up5g`. Les échanges entre fonctions du plan de contrôle (SBI, HTTP/2) restent internes à `cp5g`.

![Les trois modifications de configuration](docs/images/03-config-cp.jpg)

L'abonné de test est enregistré dans MongoDB : son IMSI, la slice autorisée (SST 1) et le réseau de données `internet`. Les clés secrètes K et OPc de la carte SIM y sont aussi stockées ; elles ne circulent jamais sur le réseau.

![L'abonné dans la base](docs/images/04-abonne.jpg)

### 3.3 Le plan usager (`up5g`)

L'UPF écoute le SMF (N4) et l'antenne (N3) sur l'IP de `up5g`. L'interface `ogstun` (10.45.0.1) est la passerelle des téléphones. Comme ils ont des adresses privées (10.45.x.x), une règle de NAT remplace leur adresse par celle de `up5g` en sortie vers Internet.

![L'UPF, ogstun et la règle de NAT](docs/images/05-plan-usager.jpg)

Dès que l'UPF démarre, le SMF établit l'association PFCP avec lui :

![Association PFCP entre le SMF et l'UPF](docs/images/06-association-pfcp.jpg)

### 3.4 L'antenne et le premier téléphone (`ran5g`)

Quand le téléphone s'allume, quatre échanges ont lieu avant que la moindre donnée circule :

```mermaid
sequenceDiagram
    participant UE as Téléphone (UE)
    participant GNB as Antenne (gNB)
    participant AMF
    participant AUSF as AUSF / UDM
    participant SMF
    participant UPF

    Note over GNB,AMF: 1. NG Setup (lien N2)
    GNB->>AMF: NG Setup Request
    AMF-->>GNB: NG Setup Response

    Note over UE,AUSF: 2. Enregistrement et authentification
    UE->>AMF: Registration Request (relayé par l'antenne)
    AMF->>AUSF: authentifier la SIM
    AUSF-->>AMF: SIM valide
    AMF-->>UE: Registration Accept

    Note over UE,UPF: 3. Ouverture de la session de données
    UE->>AMF: PDU Session Establishment Request
    AMF->>SMF: créer la session
    SMF->>UPF: PFCP Session Establishment (N4)
    UPF-->>SMF: tunnel prêt
    SMF-->>UE: adresse IP 10.45.0.x

    Note over UE,UPF: 4. Les données circulent
    UE->>UPF: paquets IP dans le tunnel GTP-U (N3)
```

Le script de démarrage lance l'antenne, attend que l'AMF l'accepte, puis allume le téléphone :

![Démarrage de l'antenne et du téléphone](docs/images/07-demarrage-ran.jpg)

Le journal du téléphone montre l'enregistrement puis l'ouverture de session, jusqu'à la création de l'interface `uesimtun0` :

![Journal du téléphone simulé](docs/images/08-journal-ue.jpg)

### 3.5 Bout en bout

Le téléphone navigue sur Internet : le ping et la requête HTTPS passent par l'antenne, le tunnel GTP-U, l'UPF puis le NAT.

![Ping et curl depuis le téléphone](docs/images/09-bout-en-bout.jpg)

## 4. Observer ce qui circule sur le réseau

### 4.1 Le tunnel GTP-U (lien N3)

Dans Wireshark, un ping du téléphone apparaît **emballé** : un premier en-tête IP de `ran5g` (192.168.252.5) vers `up5g` (192.168.252.4), l'en-tête UDP 2152, l'en-tête GTP avec l'identifiant du tunnel (TEID), puis le paquet d'origine du téléphone (10.45.0.5 → 8.8.8.8), intact.

![Encapsulation GTP-U dans Wireshark](docs/images/10-wireshark-gtp.jpg)

```
Sur le lien N3 :
[ IP ran5g → up5g | UDP 2152 | GTP-U (TEID) | IP 10.45.0.5 → 8.8.8.8 | ICMP ]
  └──────── enveloppe ajoutée par l'antenne ──┘ └──── paquet d'origine ────┘
                    retirée par l'UPF

En sortie vers Internet (N6), après le NAT :
[ IP up5g → 8.8.8.8 | ICMP ]
```

### 4.2 Le NAT (lien N6)

Capturé sur l'interface de sortie de `up5g`, le même ping a désormais l'adresse de `up5g` comme source : c'est le NAT qui l'a remplacée.

![Le ping après le NAT](docs/images/10-nat-tcpdump.jpg)

### 4.3 Les ordres du SMF à l'UPF (lien N4)

Quand le téléphone ouvre une session, le SMF envoie à l'UPF un *PFCP Session Establishment Request*. On y voit les règles qui décrivent le traitement du trafic : **PDR** (quels paquets reconnaître), **FAR** (où les envoyer), **QER** (quelle qualité de service), **URR** (quoi compter).

![Message PFCP dans Wireshark](docs/images/11-wireshark-pfcp.jpg)

## 5. Tests automatisés et non-régression

Les tests tournent **depuis le Mac**, pas depuis les VM : comme un runner de CI, ils interrogent le système sans le modifier (`multipass exec`). Ils sont rangés par couche, pour que le nom d'un test en échec indique où chercher.

| Couche | Ce qui est vérifié | Type |
| --- | --- | --- |
| `cp` | Les 10 fonctions tournent, l'AMF écoute N2, l'association PFCP (N4) est établie | Fonctionnel |
| `up` | L'UPF tourne, la règle de NAT (N6) est en place | Fonctionnel |
| `ran` | L'antenne a réussi son NG Setup, le téléphone a une adresse 10.45.x.x | Fonctionnel |
| `e2e` | Un ping va jusqu'à Internet, et il apparaît bien à la sortie de l'UPF (tcpdump) | Bout en bout |
| `nf` | Latence moyenne sous 200 ms | Non fonctionnel |
| `securite` | Une carte SIM absente de la base n'obtient pas de session | Sécurité |

Un test n'a de valeur que s'il **échoue quand quelque chose est cassé**. J'ai donc arrêté l'UPF volontairement : les tests du plan de contrôle et de l'accès radio passent toujours, ceux du plan usager et de bout en bout échouent. La panne est localisée immédiatement.

![Panne provoquée : 4 tests en échec](docs/images/13-panne.jpg)

Après redémarrage de l'UPF et reconnexion du téléphone, tout repasse au vert. C'est le principe de la **non-régression** : relancer la même batterie après chaque changement.

![Retour au vert](docs/images/14-retour-vert.jpg)

## 6. Erreurs rencontrées et points de vigilance

Les problèmes ci-dessous m'ont le plus appris.

### 6.1 Première version sur une seule VM : le ping ne revient jamais

Au départ, tout tournait dans une seule VM. Le téléphone obtenait bien une adresse, mais `ping -I uesimtun0 8.8.8.8` perdait 100 % des paquets.

**Cause** : le téléphone (10.45.0.2) et l'UPF (10.45.0.1) étaient sur la même machine, donc Linux considérait ces deux adresses comme les siennes. La réponse de Google, adressée à 10.45.0.2, était livrée localement au lieu d'être renvoyée dans le tunnel vers le téléphone ; et `ping -I uesimtun0` n'accepte que les réponses arrivant par cette interface.

**Solution** : séparer l'accès radio, le plan de contrôle et le plan usager sur trois VM. C'est aussi l'architecture réelle d'un opérateur.

### 6.2 Un faux succès avec `nr-binder`

Pour contourner le problème, j'ai essayé `nr-binder` (outil de UERANSIM). Le ping a répondu… mais un message `ERROR: ld.so: object './libdevbnd.so' ... cannot be preloaded` montrait que l'outil n'avait pas fonctionné (il cherche sa bibliothèque dans le dossier courant). Le ping était passé par la connexion normale de la VM, **pas par la 5G**.

**Leçon** : un test qui réussit ne prouve rien s'il ne vérifie pas le bon chemin. D'où le test `test_e2e_trafic_traverse_upf`, qui vérifie avec tcpdump que les paquets sortent bien de l'UPF.

### 6.3 Un compteur trompeur

J'ai d'abord cru que le compteur de la règle de NAT prouvait que le trafic traversait l'UPF. En réalité, ces paquets pouvaient venir d'ailleurs. Seule une capture sur l'interface `ogstun` le prouve.

### 6.4 Le SMF en échec avant l'installation de l'UPF : normal

Après la configuration du plan de contrôle, le journal du SMF répétait :

```
[pfcp] WARNING: [1] LOCAL  No Reponse. Give up! for step 1 type 5 peer [192.168.252.4]:8805
[smf] WARNING: Retry association with peer failed [192.168.252.4]:8805
```

`type 5` est le message *PFCP Association Setup Request*. L'UPF n'existait pas encore : le SMF réessaie toutes les dix secondes, et l'association réussit dès que l'UPF démarre. Ce n'est pas une erreur de configuration, c'est le comportement attendu, y compris en production quand un UPF redémarre.

### 6.5 tcpdump ne peut pas écrire dans le dossier partagé

`sudo tcpdump -w ~/tp/captures/x.pcap` échouait avec `Couldn't change ownership of savefile`. Par sécurité, tcpdump abandonne les droits root et donne le fichier à l'utilisateur `tcpdump`, ce que refuse le dossier partagé avec le Mac. **Solution** : capturer dans `/tmp`, puis copier le fichier.

### 6.6 Autres points de vigilance

| Problème | Cause | Solution |
| --- | --- | --- |
| Le téléphone a une adresse mais n'atteint plus Internet après un redémarrage | La règle de NAT et `ip_forward` ne sont pas persistants | Relancer `up/02-configurer.sh` (piste : `iptables-persistent`) |
| Plus rien ne marche après un redémarrage du Mac | Les VM peuvent changer d'adresse IP | Relancer `mac/00-creer-vms.sh`, puis les scripts `02-configurer.sh` |
| Fenêtre « Daemons using outdated libraries » qui bloque l'installation | Question interactive de `needrestart` sur Ubuntu 22.04 | Configuration `$nrconf{restart} = 'a'` ajoutée par les scripts |
| `multipass: command not found` alors que Homebrew le dit installé | Installation du paquet interrompue | `brew reinstall --cask multipass` |
| Scripts relancés plusieurs fois | Risque d'empiler les modifications | Chaque script repart d'une copie `.orig` du fichier de configuration |
| Espace disque | Trois VM occupent environ 30 Go | Vérifier l'espace libre avant de commencer |

## 7. Reproduire le lab

Prérequis : un Mac (Apple Silicon testé) avec [Multipass](https://multipass.run), environ 6 Go de mémoire libre et 30 Go de disque.

```bash
# Sur le Mac
bash mac/00-creer-vms.sh

# Dans cp5g (multipass shell cp5g)
bash ~/tp/cp/01-installer.sh && bash ~/tp/cp/02-configurer.sh

# Dans up5g (multipass shell up5g)
bash ~/tp/up/01-installer.sh && bash ~/tp/up/02-configurer.sh

# Dans ran5g (multipass shell ran5g)
bash ~/tp/ran/01-installer.sh && bash ~/tp/ran/02-configurer.sh && bash ~/tp/ran/03-demarrer.sh

# Sur le Mac : les tests
python3 -m venv .venv && .venv/bin/pip install -r tests/requirements.txt
.venv/bin/pytest -v tests/
```

Organisation du dépôt :

```
.
├── mac/00-creer-vms.sh        crée les 3 VM et écrit ips.env
├── cp/                        installation et configuration du plan de contrôle
├── up/                        installation et configuration de l'UPF, NAT
├── ran/                       compilation de UERANSIM, configuration, démarrage
├── commun/fonctions.sh        fonctions partagées par les scripts
├── tests/test_labo_5g.py      tests automatisés (pytest)
└── docs/images/               captures utilisées dans ce README
```

## 8. Ce que j'ai appris, limites et suite

**Ce que j'ai appris**

- La séparation **plan de contrôle / plan usager** n'est pas qu'un schéma : elle change où passent les paquets, et je l'ai vue dans les captures.
- Une interface 3GPP, c'est concret : une adresse, un port, un protocole qu'on peut capturer (NGAP, PFCP, GTP-U).
- Un test doit prouver le **bon chemin**, pas seulement un résultat (le faux succès de `nr-binder`).
- Ranger les tests **par couche** permet de localiser une panne sans lire un seul journal.

**Limites du lab**

- Les fonctions tournent comme des services Linux, pas en conteneurs sur Kubernetes.
- Une seule instance de chaque fonction, sans redondance.
- La radio est simulée.

**Suite prévue**

1. **Slicing** : deux slices (S-NSSAI différents), chacune avec son SMF et son UPF.
2. **Orchestration** : une petite API qui reçoit une demande (« une slice basse latence pour un client ») et déploie la slice automatiquement.
3. **Kubernetes** : faire tourner les fonctions du cœur en conteneurs (CNF) avec Helm.
4. **GitLab CI** : lancer les tests automatiquement à chaque modification du dépôt.

## Références

- [Open5GS](https://open5gs.org) : cœur de réseau 5G SA open source
- [UERANSIM](https://github.com/aligungr/UERANSIM) : simulateur d'antenne et de téléphone 5G
- 3GPP TS 23.501 : architecture du système 5G
