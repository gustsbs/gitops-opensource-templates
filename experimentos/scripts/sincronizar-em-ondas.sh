#!/usr/bin/env bash
# Sincroniza em ondas as Applications de um projeto do Argo CD que ficaram
# OutOfSync depois de uma mudança na base/ (ex.: nova tag de imagem).
#
# Só entram automaticamente as apps em que TODOS os recursos OutOfSync são
# do tipo permitido (padrão: Deployment). Apps com outra divergência (drift
# manual, ConfigMap, Ingress...) vão para a lista "revisar à mão" e não são
# tocadas - o script nunca sincroniza mudança que não seja a da onda.
#
# Uso:
#   ./sincronizar-em-ondas.sh --dry-run                  # só lista
#   ./sincronizar-em-ondas.sh --canario wordpress-x-prod # 1 ou mais apps
#   ./sincronizar-em-ondas.sh --lote 25 --pausa 60       # o restante
#
# Opções: --projeto (wordpress) --lote (25) --pausa s (30) --timeout s (600)
#         --tipos "Deployment,CronJob" --canario <app> (repetível) --dry-run
# Requer: argocd CLI logado (argocd login ...) e jq.
# Gera: ondas-<data>.csv (app,lote,inicio,fim,resultado) para medir o tempo
#       de propagação (evidência do estudo de caso).
set -euo pipefail

PROJETO=wordpress; LOTE=25; PAUSA=30; TIMEOUT=600; TIPOS=Deployment
DRY=0; CANARIO=()
while [[ $# -gt 0 ]]; do
  case $1 in
    --projeto) PROJETO=$2; shift 2 ;;
    --lote)    LOTE=$2; shift 2 ;;
    --pausa)   PAUSA=$2; shift 2 ;;
    --timeout) TIMEOUT=$2; shift 2 ;;
    --tipos)   TIPOS=$2; shift 2 ;;
    --canario) CANARIO+=("$2"); shift 2 ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) sed -n '2,22p' "$0"; exit 0 ;;
    *) echo "opção desconhecida: $1" >&2; exit 2 ;;
  esac
done
for c in argocd jq; do command -v "$c" >/dev/null || { echo "falta: $c" >&2; exit 1; }; done

agora() { date '+%Y-%m-%dT%H:%M:%S%z'; }
CSV="ondas-$(date +%Y%m%d-%H%M%S).csv"

# Classifica as apps OutOfSync do projeto: aptas x revisar à mão
JSON=$(argocd app list -p "$PROJETO" -o json)
FILTRO='[.[] | select(.status.sync.status=="OutOfSync")
         | {n: .metadata.name,
            k: ([.status.resources[]? | select(.status=="OutOfSync") | .kind] | unique)}]'
CLASS=$(jq -c --arg t "$TIPOS" "$FILTRO"' | map(. + {ok: (.k - ($t|split(",")) | length == 0)})' <<<"$JSON")
mapfile -t APTAS   < <(jq -r '.[] | select(.ok) | .n' <<<"$CLASS" | sort)
mapfile -t REVISAR < <(jq -r '.[] | select(.ok|not) | "\(.n)  [\(.k|join(","))]"' <<<"$CLASS" | sort)

if ((${#CANARIO[@]})); then
  for a in "${CANARIO[@]}"; do
    printf '%s\n' "${APTAS[@]}" | grep -qx "$a" || { echo "canário $a não está apto (sincronizado ou com outra divergência)" >&2; exit 1; }
  done
  APPS=("${CANARIO[@]}")
else
  APPS=("${APTAS[@]}")
fi

echo "Projeto: $PROJETO | aptas: ${#APTAS[@]} | nesta execução: ${#APPS[@]} | revisar à mão: ${#REVISAR[@]}"
((${#REVISAR[@]})) && printf '  revisar: %s\n' "${REVISAR[@]}"
if ((DRY)); then printf '  %s\n' "${APPS[@]}"; exit 0; fi
((${#APPS[@]})) || { echo "Nada a sincronizar."; exit 0; }

echo "app,lote,inicio,fim,resultado" > "$CSV"
n=0
for ((i=0; i<${#APPS[@]}; i+=LOTE)); do
  n=$((n+1)); lote=("${APPS[@]:i:LOTE}"); ini=$(agora)
  echo "== Lote $n (${#lote[@]} apps) $ini"
  argocd app sync "${lote[@]}" --apply-out-of-sync-only --async >/dev/null
  if argocd app wait "${lote[@]}" --sync --health --timeout "$TIMEOUT" >/dev/null; then res=ok; else res=falha; fi
  fim=$(agora)
  for a in "${lote[@]}"; do echo "$a,$n,$ini,$fim,$res" >> "$CSV"; done
  if [[ $res != ok ]]; then
    echo "Lote $n não ficou Synced/Healthy em ${TIMEOUT}s. Parando. Veja: argocd app get <app>" >&2
    exit 1
  fi
  echo "   ok ($fim)"
  (( i + LOTE < ${#APPS[@]} )) && sleep "$PAUSA"
done
echo "Concluído. Registro: $CSV"
