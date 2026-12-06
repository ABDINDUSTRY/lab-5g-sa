"""Tests automatisés du labo 5G, lancés DEPUIS LE MAC (comme un runner GitLab CI).

Chaque test interroge une VM avec « multipass exec ». Lancement, depuis ~/tp-5g :
    .venv/bin/pytest -v tests/

Les tests sont rangés par couche : si un test échoue, son nom indique où chercher.
"""
import re
import subprocess
import time
from pathlib import Path

import pytest

TP = Path(__file__).resolve().parent.parent
PLAGE_IP_TELEPHONES = "10.45."
CIBLE_INTERNET = "8.8.8.8"
LATENCE_MAX_MS = 200          # seuil arbitraire pour un labo
IMSI_CONNU = "imsi-999700000000001"
IMSI_INCONNU = "imsi-999700000000099"


def lire_ips():
    ips = {}
    for ligne in (TP / "ips.env").read_text().splitlines():
        if "=" in ligne and not ligne.startswith("#"):
            cle, valeur = ligne.split("=", 1)
            ips[cle.strip()] = valeur.strip()
    return ips


IPS = lire_ips()


def vm(nom, commande, timeout=60):
    """Exécute une commande bash dans une VM et renvoie le résultat."""
    return subprocess.run(
        ["multipass", "exec", nom, "--", "bash", "-c", commande],
        capture_output=True, text=True, timeout=timeout,
    )


# ---------- Couche 1 : plan de contrôle (cp5g) ----------

@pytest.mark.parametrize("nf", ["nrf", "scp", "amf", "smf", "ausf", "udm", "udr", "pcf", "nssf", "bsf"])
def test_cp_fonction_active(nf):
    """Chaque fonction du plan de contrôle tourne."""
    r = vm("cp5g", f"systemctl is-active open5gs-{nf}d")
    assert r.stdout.strip() == "active", f"open5gs-{nf}d n'est pas actif sur cp5g"


def test_cp_amf_ecoute_les_antennes():
    """L'AMF écoute NGAP (lien N2, SCTP 38412) sur l'adresse réseau de cp5g."""
    r = vm("cp5g", "sudo ss -lnS")
    assert f"{IPS['CP_IP']}:38412" in r.stdout, "L'AMF n'écoute pas les antennes"


def test_cp_smf_associe_a_upf():
    """Le SMF a établi l'association PFCP (lien N4) avec l'UPF de up5g."""
    r = vm("cp5g", "sudo grep -i 'associated' /var/log/open5gs/smf.log")
    assert IPS["UP_IP"] in r.stdout, "Pas d'association PFCP entre le SMF et l'UPF"


# ---------- Couche 2 : plan usager (up5g) ----------

def test_up_upf_actif():
    r = vm("up5g", "systemctl is-active open5gs-upfd")
    assert r.stdout.strip() == "active", "L'UPF n'est pas actif sur up5g"


def test_up_nat_vers_internet():
    """La règle de NAT du lien N6 est en place (elle disparaît au redémarrage de la VM)."""
    r = vm("up5g", "sudo iptables -t nat -S POSTROUTING")
    assert "10.45.0.0/16" in r.stdout and "MASQUERADE" in r.stdout


# ---------- Couche 3 : accès radio et téléphone (ran5g) ----------

def test_ran_antenne_acceptee_par_amf():
    """L'antenne a réussi son NG Setup avec l'AMF."""
    r = vm("ran5g", "grep -c 'NG Setup procedure is successful' ~/logs-5g/gnb.log")
    assert r.returncode == 0, "L'antenne n'a pas été acceptée : lancer ran/03-demarrer.sh"


def test_ran_telephone_a_une_adresse_ip():
    """Le téléphone est enregistré et le SMF lui a attribué une adresse."""
    r = vm("ran5g", "ip -4 -o addr show uesimtun0")
    assert PLAGE_IP_TELEPHONES in r.stdout, "Le téléphone n'a pas de session"


# ---------- Couche 4 : bout en bout ----------

def test_e2e_trafic_vers_internet():
    """Un ping depuis le téléphone va jusqu'à Internet et revient."""
    r = vm("ran5g", f"ping -I uesimtun0 -c 3 -W 2 {CIBLE_INTERNET}")
    assert r.returncode == 0, r.stdout + r.stderr


def test_e2e_trafic_traverse_upf():
    """Les paquets du téléphone apparaissent bien à la sortie de l'UPF (interface ogstun)."""
    capture = subprocess.Popen(
        ["multipass", "exec", "up5g", "--", "sudo", "timeout", "12",
         "tcpdump", "-i", "ogstun", "-n", "-l", "-c", "2", "icmp"],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
    )
    time.sleep(3)
    vm("ran5g", f"ping -I uesimtun0 -c 3 -W 2 {CIBLE_INTERNET}")
    sortie, _ = capture.communicate(timeout=20)
    assert "ICMP echo request" in sortie and PLAGE_IP_TELEPHONES in sortie, sortie


# ---------- Non fonctionnel ----------

def test_nf_latence_acceptable():
    """La latence moyenne à travers le réseau 5G reste sous le seuil."""
    r = vm("ran5g", f"ping -I uesimtun0 -c 5 -W 2 {CIBLE_INTERNET}")
    assert r.returncode == 0
    moyenne = re.search(r"= [\d.]+/([\d.]+)/", r.stdout)
    assert moyenne, "Latence illisible"
    assert float(moyenne.group(1)) < LATENCE_MAX_MS


# ---------- Sécurité ----------

def test_securite_abonne_inconnu_refuse():
    """Une carte SIM absente de la base ne doit pas obtenir de session."""
    commande = (
        f"sed 's/{IMSI_CONNU}/{IMSI_INCONNU}/' ~/UERANSIM/config/tp-ue.yaml > /tmp/ue-inconnu.yaml"
        " && sudo timeout 15 ~/UERANSIM/build/nr-ue -c /tmp/ue-inconnu.yaml; true"
    )
    r = vm("ran5g", commande, timeout=40)
    sortie = r.stdout + r.stderr
    assert "UERANSIM" in sortie, "Le téléphone de test n'a pas démarré"
    assert "TUN interface" not in sortie, "Un abonné inconnu a obtenu une session !"
