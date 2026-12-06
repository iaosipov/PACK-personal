#!/usr/bin/env bash
# check-pack-cards.sh — серверный детектор оформления карточек пака (R1–R3).
#
# see DP.SC.206, DP.ROLE.105 (WP-114). Восстановление проверок утраченного
# pack-lint.sh (репозиторий DS-MCP/knowledge-mcp удалён). Метод: DP.M.088.
#
# Правила:
#   R1 — обязательные поля frontmatter у каждой entity-карточки: id, status
#        и имя (name, title или name_ru — все три встречаются в живых паках;
#        смягчение согласовано с владельцем 06.12.2026, WP-114 Ф3).
#   R2 — идентификатор по SPF.SPEC.001: CONTEXT.TYPE.NNN (контекст 2–4 заглавные,
#        номер ровно 3 цифры), тип зарегистрирован (карта ниже, источник —
#        манифест пака), id: во frontmatter совпадает с кодом в имени файла.
#        Файл, похожий на карточку, но не прошедший формат, — нарушение,
#        а не пропуск (защита от ложного pass).
#   R3 — тип карточки соответствует папке размещения (карта ниже).
#
# R4 (уникальность ID) — НЕ здесь: check-pack-collisions.sh.
#
# Самодостаточный: bash + find/grep + один проход awk (mawk-совместимо,
# без ENDFILE) — секунды на полутора тысячах карточек.
#
# Использование:
#   check-pack-cards.sh              # все правила R1–R3
#   check-pack-cards.sh --rule R1    # одно правило (для отдельной джобы CI)
#   REPO_ROOT=/path check-pack-cards.sh
#
# Allowlist существующих нарушений (решение владельца пака, WP-114 Ф3):
#   .github/scripts/pack-cards-allowlist.txt — строки "<RULE> <путь от корня репо>",
#   '#' — комментарий. Запись глушит ровно одно правило для одного файла.

set -euo pipefail

REPO_ROOT="${REPO_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
RULE="all"
while [ $# -gt 0 ]; do
  case "$1" in
    --rule) RULE="${2:?--rule требует значение R1|R2|R3}"; shift 2 ;;
    *) echo "неизвестный аргумент: $1" >&2; exit 2 ;;
  esac
done
case "$RULE" in all|R1|R2|R3) ;; *) echo "недопустимое правило: $RULE (ожидается R1|R2|R3)" >&2; exit 2 ;; esac

ALLOWLIST="$REPO_ROOT/.github/scripts/pack-cards-allowlist.txt"

# --- Карта папок и реестр типов -------------------------------------------------
# Источник: SPF.SPEC.001 (базовые типы) + 00-pack-manifest.md паков (расширенные).
# При регистрации нового расширенного типа в манифесте — добавить его сюда.
# ВНИМАНИЕ: спецификация ограничивает тип 1–6 заглавными; CONCEPT/RUNBOOK/ROADMAP/
# EXOCORTEX длиннее — исторические коды, коды неизменяемы (SPF.SPEC.001), поэтому
# приняты как зарегистрированные исключения (дрейф спеки зафиксирован в WP-114).
# Формат: ТИП:папка, несколько папок через '+'.

BASE_MAP="M:03-methods METHOD:03-methods WP:04-work-products FM:05-failure-modes FAIL:05-failure-modes D:01-domain-contract+02-domain-entities R:02-domain-entities ROLE:02-domain-entities CHR:02-domain-entities SOTA:06-sota MAP:07-map SC:08-service-clauses"

# Расширенные типы DP-пака (раскладка зафиксирована по дереву 06.12.2026)
DP_EXT_MAP="ONT:01-domain-contract AISYS:02-domain-entities ARCH:02-domain-entities ASSIST:02-domain-entities CONCEPT:02-domain-entities ECON:02-domain-entities EXOCORTEX:02-domain-entities IWE:02-domain-entities KR:02-domain-entities NAV:02-domain-entities ORG:02-domain-entities ROADMAP:02-domain-entities RUNBOOK:02-domain-entities SYS:02-domain-entities"

# Расширенные типы PD-пака (раскладка зафиксирована по дереву 06.12.2026;
# живут в подпапках 02-domain-entities: formalizations/, principles/, states/, ...)
PD_EXT_MAP="FORM:02-domain-entities PRINC:02-domain-entities STATE:02-domain-entities CAT:02-domain-entities ARCH:02-domain-entities QUAL:02-domain-entities SPEC:02-domain-entities"

# --- Обход карточек: find отбирает кандидатов, один awk проверяет все ----------
# Кандидат: basename начинается с «2–4 заглавные + точка».
# Исключаем: .git, archive, inbox, шаблоны (_*), node_modules.

VIOLATIONS=$(find "$REPO_ROOT" -name "*.md" -type f 2>/dev/null \
  | grep -v '/\.git/' | grep -v '/archive/' | grep -v '/inbox/' \
  | grep -v '/_template/' | grep -v '/node_modules/' \
  | awk -F/ '$NF ~ /^[A-Z]{2,4}\./' \
  | sort \
  | tr '\n' '\0' \
  | xargs -0 awk \
      -v repo="$REPO_ROOT" \
      -v basemap="$BASE_MAP" \
      -v extmap_dp="$DP_EXT_MAP" \
      -v extmap_pd="$PD_EXT_MAP" \
      -v allowfile="$ALLOWLIST" '
    BEGIN {
      n = split(basemap, a, " "); for (i = 1; i <= n; i++) { split(a[i], kv, ":"); folder[kv[1]] = kv[2] }
      n = split(extmap_dp, a, " "); for (i = 1; i <= n; i++) { split(a[i], kv, ":"); ext["DP", kv[1]] = kv[2] }
      n = split(extmap_pd, a, " "); for (i = 1; i <= n; i++) { split(a[i], kv, ":"); ext["PD", kv[1]] = kv[2] }
      while ((getline line < allowfile) > 0) {
        gsub(/\r/, "", line)
        if (line ~ /^#/ || line == "") continue
        allowed[line] = 1
      }
      close(allowfile)
      cur = ""
    }
    function emit(rule, msg,   key) {
      key = rule " " rel
      if (key in allowed) return
      printf "%s\t%s\t%s\n", rule, rel, msg
    }
    function flush(   base, code, type, context, folders, nf, f, i, ok, missing) {
      if (cur == "") return
      base = cur; sub(/.*\//, "", base)
      # R2: строгий формат имени
      if (!match(base, /^[A-Z]{2,4}\.[A-Z]{1,12}\.[0-9]{3}(-.+)?\.md$/)) {
        emit("R2", "имя файла не соответствует формату CONTEXT.TYPE.NNN[-slug].md")
        return
      }
      code = substr(base, 1, RLENGTH)
      sub(/(-.+)?\.md$/, "", code)
      context = code; sub(/\..*/, "", context)
      type = code; sub(/^[A-Z]+\./, "", type); sub(/\..*/, "", type)
      folders = (type in folder) ? folder[type] : (((context, type) in ext) ? ext[context, type] : "")
      if (folders == "") {
        emit("R2", "тип \047" type "\047 не зарегистрирован (SPF.SPEC.001 + манифест пака)")
        return
      }
      checked++
      # R3: ожидаемая папка присутствует в пути (вложенность внутри неё допустима —
      # конвенция PD-пака: 02-domain-entities/formalizations/ и т.п.)
      nf = split(folders, f, "+"); ok = 0
      for (i = 1; i <= nf; i++) if (index("/" rel "/", "/" f[i] "/") > 0) ok = 1
      if (!ok) emit("R3", "тип \047" type "\047 ожидается в: " folders)
      # R1: обязательные поля (имя = name | title | name_ru)
      if (!has_fm) {
        emit("R1", "frontmatter отсутствует целиком")
      } else {
        missing = ""
        if (!has_id)     missing = missing "; нет поля \047id\047"
        if (!has_name)   missing = missing "; нет имени (name/title/name_ru)"
        if (!has_status) missing = missing "; нет поля \047status\047"
        if (missing != "") emit("R1", substr(missing, 3))
      }
      # R2: id во frontmatter = код в имени файла
      if (has_fm && fm_id != "" && fm_id != code)
        emit("R2", "id \047" fm_id "\047 во frontmatter не совпадает с кодом файла \047" code "\047")
    }
    FNR == 1 {
      flush()
      cur = FILENAME; rel = cur; sub("^" repo "/", "", rel)
      has_fm = 0; fm_done = 0; in_fm = 0
      has_id = 0; has_name = 0; has_status = 0; fm_id = ""
      if ($0 ~ /^---\r?$/) { has_fm = 1; in_fm = 1 }
      next
    }
    in_fm && /^---\r?$/ { in_fm = 0; fm_done = 1; next }
    in_fm {
      line = $0; gsub(/\r/, "", line)
      if (line ~ /^id[ \t]*:/)     { has_id = 1;     v = line; sub(/^id[ \t]*:[ \t]*/, "", v);     gsub(/^["\047]|["\047]$/, "", v); fm_id = v }
      if (line ~ /^name[ \t]*:/ || line ~ /^title[ \t]*:/ || line ~ /^name_ru[ \t]*:/) { has_name = 1 }
      if (line ~ /^status[ \t]*:/) { has_status = 1 }
      next
    }
    END { flush(); printf "CHECKED\t%d\n", checked > "/dev/stderr" }
  ' 2>/tmp/check-pack-cards-checked.$$ || true)

CHECKED=$(sed -n 's/^CHECKED\t//p' /tmp/check-pack-cards-checked.$$ 2>/dev/null | awk '{s += $1} END {print s+0}')
rm -f /tmp/check-pack-cards-checked.$$
CHECKED="${CHECKED:-0}"

# --- Вердикт ----------------------------------------------------------------------

FAILED=0

report_rule() { # $1=правило $2=подсказка
  local rule="$1" hint="$2" lines count
  lines=$(printf '%s\n' "$VIOLATIONS" | grep -c "^$rule	" || true)
  count=$lines
  if [ "$count" -gt 0 ]; then
    echo ""
    echo "❌ pack-lint [$rule]: нарушений — $count:"
    echo ""
    printf '%s\n' "$VIOLATIONS" | grep "^$rule	" | awk -F'\t' '{print "  " $2 ": " $3}'
    echo ""
    echo "$hint"
    FAILED=1
  else
    echo "✅ pack-lint [$rule]: нарушений не обнаружено"
  fi
}

if [ "$RULE" = "all" ] || [ "$RULE" = "R1" ]; then
  report_rule "R1" "Каждая карточка обязана иметь frontmatter: id, имя (name/title/name_ru), status (шаблоны пака)."
fi
if [ "$RULE" = "all" ] || [ "$RULE" = "R2" ]; then
  report_rule "R2" "Формат идентификатора: CONTEXT.TYPE.NNN по SPF.SPEC.001; id: во frontmatter = код в имени файла."
fi
if [ "$RULE" = "all" ] || [ "$RULE" = "R3" ]; then
  report_rule "R3" "Тип карточки определяет папку размещения (карта SPF.SPEC.001 + манифест пака)."
fi

echo ""
if [ "$FAILED" -eq 0 ]; then
  echo "✅ pack-lint [R1–R3]: карточек проверено — $CHECKED, нарушений нет"
  exit 0
fi
echo "Исправьте нарушения или (для существующего baseline, решением владельца пака)"
echo "добавьте строку в .github/scripts/pack-cards-allowlist.txt"
exit 1
