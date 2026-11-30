#!/usr/bin/env bash
# Sonda contínua de disponibilidade de uma URL: uma requisição por segundo,
# limite de 5 s, registrando horário, código HTTP e tempo. Usada durante a
# sincronização da produção do GLPI (E3 e E5).
# Uso: ./sonda-http.sh <url> <rotulo>     (Ctrl+C para parar e ver o resumo)
# Ex.: ./sonda-http.sh https://glpi.exemplo.edu.br/ producao
set -u
URL=${1:?url}; ROT=${2:?rotulo}
EVID=${EVID:-$PWD/evidencias}; mkdir -p "$EVID"
OUT="$EVID/sonda-$ROT-$(date +%Y%m%d-%H%M%S).tsv"
echo "gravando em $OUT"
resumo() {
  echo; echo "== resumo ($OUT)"
  awk -F'\t' '{n++; c[$2]++; if($2!~/^[23]/){f++; if(!ini)ini=$1; fim=$1}} END{for(k in c) print "  "k": "c[k]; printf "  total=%d falhas=%d disponibilidade=%.3f%%\n",n,f,(n-f)*100/n; if(f) print "  primeira falha "ini" / última "fim}' "$OUT"
  exit 0
}
trap resumo INT TERM
while true; do
  printf '%s\t%s\n' "$(date +%H:%M:%S.%3N)" "$(curl -sk -o /dev/null -m 5 -w '%{http_code}\t%{time_total}' "$URL")" >> "$OUT"
  sleep 1
done
