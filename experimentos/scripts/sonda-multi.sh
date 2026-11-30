#!/usr/bin/env bash
# Sonda de disponibilidade em vários sites ao mesmo tempo: 1 requisição/s por
# host, cada uma com limite de 5 s. Mede a janela de troca de pod de cada site
# durante as ondas (E4).
#
# Uso: ./sonda-multi.sh <arquivo-de-hosts> <rotulo>    (Ctrl+C para parar)
#      ./sonda-multi.sh evidencias/amostra-hosts.txt ondas
# Gera evidencias/sonda-<rotulo>-<data>/<host>.tsv (hora, código, tempo) e,
# ao parar, resumo.tsv: host, total, falhas, primeira e última falha, maior tempo.
# Não altera nada no cluster. Rodar de uma rede que alcance os sites.
set -u
LISTA=${1:?arquivo de hosts}; ROT=${2:?rotulo}
EVID=${EVID:-$PWD/evidencias}
OUT="$EVID/sonda-$ROT-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"; echo "gravando em $OUT ($(grep -c . "$LISTA") hosts)"

sonda() {  # $1 = host
  local f="$OUT/$1.tsv"
  while true; do
    printf '%s\t%s\n' "$(date +%H:%M:%S.%3N)" \
      "$(curl -sk -o /dev/null -m 5 -w '%{http_code}\t%{time_total}' "https://$1/")" >> "$f"
    sleep 1
  done
}

resumo() {
  # shellcheck disable=SC2046  # um PID por palavra
  kill $(jobs -p) 2>/dev/null; wait 2>/dev/null
  printf 'host\ttotal\tfalhas\tprimeira_falha\tultima_falha\tmax_tempo_s\n' > "$OUT/resumo.tsv"
  for f in "$OUT"/*.tsv; do
    [ "$(basename "$f")" = resumo.tsv ] && continue
    awk -F'\t' -v h="$(basename "$f" .tsv)" '
      {n++; if($3>m)m=$3; if($2!~/^[23]/){x++; if(!a)a=$1; b=$1}}
      END{printf "%s\t%d\t%d\t%s\t%s\t%.3f\n",h,n,x,(a?a:"-"),(b?b:"-"),m}' "$f" >> "$OUT/resumo.tsv"
  done
  echo; echo "== resumo: $OUT/resumo.tsv"
  awk -F'\t' 'NR>1{h++; n+=$2; x+=$3; if($3)c++} END{printf "  hosts=%d com_falha=%d requisicoes=%d falhas=%d disponibilidade=%.3f%%\n",h,c,n,x,(n-x)*100/n}' "$OUT/resumo.tsv"
  exit 0
}
trap resumo INT TERM

while read -r h; do [ -n "$h" ] && sonda "$h" & done < "$LISTA"
wait
