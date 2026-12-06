# Fonctions partagées par les scripts qui tournent DANS les VM.
# Ce fichier n'est pas lancé directement : les autres scripts le chargent avec "source".

etape() { echo; echo "==> $*"; }

# Vérifie qu'on lance le script sur la bonne VM (évite d'installer l'UPF sur la mauvaise machine).
verifier_vm() {
  if [ "$(hostname)" != "$1" ]; then
    echo "Ce script se lance dans la VM $1 (tu es sur $(hostname))."
    echo "Sur le Mac : multipass shell $1"
    exit 1
  fi
}

# Charge CP_IP, UP_IP et RAN_IP, écrits par mac/00-creer-vms.sh.
charger_ips() {
  if [ ! -f "$HOME/tp/ips.env" ]; then
    echo "Fichier ~/tp/ips.env introuvable : lance d'abord mac/00-creer-vms.sh sur le Mac."
    exit 1
  fi
  # shellcheck disable=SC1091
  source "$HOME/tp/ips.env"
  echo "Adresses du labo : cp5g=$CP_IP  up5g=$UP_IP  ran5g=$RAN_IP"
}

# Empêche la fenêtre "Daemons using outdated libraries" de bloquer les installations.
pas_de_fenetre_needrestart() {
  if [ -d /etc/needrestart ]; then
    sudo mkdir -p /etc/needrestart/conf.d
    echo "\$nrconf{restart} = 'a';" | sudo tee /etc/needrestart/conf.d/99-tp.conf >/dev/null
  fi
}

installer() { sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"; }

ajouter_depot_open5gs() {
  if ! grep -rq "open5gs" /etc/apt/sources.list.d/ 2>/dev/null; then
    installer software-properties-common
    sudo add-apt-repository -y ppa:open5gs/latest
    sudo apt-get update
  fi
}

# Garde une copie du fichier de configuration d'origine (.orig) et repart toujours de cette copie.
# Ainsi, le script de configuration peut être relancé sans empiler les modifications.
partir_de_l_original() {
  local f="$1"
  [ -f "$f.orig" ] || sudo cp "$f" "$f.orig"
  sudo cp "$f.orig" "$f"
}

montrer_modifications() {
  echo "--- Modifications de $1 (lignes - : avant, lignes + : après)"
  if diff -q "$1.orig" "$1" >/dev/null; then
    echo "(aucune)"
  else
    diff -u "$1.orig" "$1" | grep -E '^[-+] ' || true
  fi
}
