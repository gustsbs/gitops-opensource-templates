#!/usr/bin/env bash
# Monta a amostra de hosts da sonda (E4): cerca de 3 sites por lote previsto
# (1 a cada 8 na ordem alfabética das Applications, a mesma das ondas), mais
# os canários e os portais maiores. Usa a coleta "antes" (hosts.txt e
# argocd-apps.tsv) gerada por coleta-estado.sh.
# Uso: ./montar-amostra.sh evidencias/<data>-antes
# Variáveis: DOMINIO (exemplo.edu.br); EXTRAS: hosts sempre incluídos
#            (portal.exemplo.edu.br).
set -euo pipefail
A=${1:?pasta da coleta antes}
DOMINIO=${DOMINIO:-exemplo.edu.br}
read -r -a EXT <<< "${EXTRAS:-portal.$DOMINIO}"
OUT="$(dirname "$A")/amostra-hosts.txt"
DOM_RE=${DOMINIO//./\\.}
{
  cut -f1 "$A/argocd-apps.tsv" | sort | awk 'NR%8==1' | sed -E 's/^wordpress-//; s/-prod$//' \
    | while read -r s; do grep -m1 -E "^(www\\.)?$s\\.$DOM_RE\$" "$A/hosts.txt" || true; done
  printf '%s\n' "${EXT[@]}"
} | grep -v '^www\.' | sort -u > "$OUT"
echo "$(wc -l < "$OUT") hosts em $OUT"
