#!/usr/bin/env bash
# يراقب حجم ملفات الكود: تنبيه فوق 800 سطر، وإيقاف فوق 1300 (الحل: تقسيم الملف حسب الموضوع)
set -euo pipefail
warn=800; max=1300; fail=0
while IFS= read -r f; do
  n=$(wc -l < "$f")
  if [ "$n" -gt "$max" ]; then echo "::error file=$f::$n سطر (الحد $max) — قسّم الملف"; fail=1
  elif [ "$n" -gt "$warn" ]; then echo "::warning file=$f::$n سطر — كبير، يفضّل تقسيمه"; fi
done < <(find lib packages/dawadiya_core/lib server/lib -name '*.dart' | sort)
exit $fail
