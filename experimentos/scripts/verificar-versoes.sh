#!/usr/bin/env bash
# Lê a versão do PHP e do nginx DENTRO de cada imagem, pelo digest (imutável).
# Como a QP4 mostra que 100% dos pods executavam esses digests, a versão da
# imagem é a versão em execução. Só lê: baixa as imagens e roda "php -v"/"nginx -v".
# Requer: docker e login no registry (docker login <registry>).
# Uso: ./verificar-versoes.sh [imagens.tsv]   -> grava versoes-<data>.tsv no diretório atual
set -uo pipefail
LISTA=$(realpath "${1:-imagens.tsv}")
OUT="versoes-$(date +%Y%m%d-%H%M).tsv"
printf 'evento\tmomento\tcomponente\tdigest\tphp\tnginx\n' > "$OUT"
grep -v "^#" "$LISTA" | while IFS=$'\t' read -r ev mom comp img; do
  [ -z "$img" ] && continue
  printf '%-7s %-13s %-24s ' "$ev" "$mom" "$comp"
  if ! docker pull -q "$img" >/dev/null 2>&1; then echo "FALHOU o pull"; printf '%s\t%s\t%s\t%s\tpull-falhou\t\n' "$ev" "$mom" "$comp" "${img#*@}" >> "$OUT"; continue; fi
  php=$(docker run --rm --entrypoint sh "$img" -c 'command -v php >/dev/null && php -r "echo PHP_VERSION;"' 2>/dev/null)
  ngx=$(docker run --rm --entrypoint sh "$img" -c 'command -v nginx >/dev/null && nginx -v 2>&1 | sed "s#.*nginx/##"' 2>/dev/null)
  echo "php=${php:--}  nginx=${ngx:--}"
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$ev" "$mom" "$comp" "${img#*@}" "${php:--}" "${ngx:--}" >> "$OUT"
done
echo; echo "Resultado: $(pwd)/$OUT"
