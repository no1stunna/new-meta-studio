#!/bin/bash
set -e

# ─── Config ───────────────────────────────────────────────
SERVICE_NAME="new-meta-studio"
REPO_URL="https://github.com/no1stunna/new-meta-studio"
BRANCH="main"
# ──────────────────────────────────────────────────────────

if [ -z "$RENDER_API_KEY" ]; then
  echo "❌  Не задан RENDER_API_KEY"
  echo "    Запусти: export RENDER_API_KEY=твой_токен"
  exit 1
fi

echo "👤  Получаем ID владельца..."

OWNER_RESPONSE=$(curl -s \
  -H "Authorization: Bearer $RENDER_API_KEY" \
  "https://api.render.com/v1/owners?limit=1")

echo "    Raw: $OWNER_RESPONSE" # debug

OWNER_ID=$(echo "$OWNER_RESPONSE" \
  | python3 -c "import sys,json; d=json.load(sys.stdin); print(d[0]['owner']['id'])" 2>/dev/null)

if [ -z "$OWNER_ID" ]; then
  echo "❌  Не удалось получить owner ID. Ответ Render:"
  echo "$OWNER_RESPONSE"
  exit 1
fi

echo "    Owner ID: $OWNER_ID"
echo ""
echo "🔍  Ищем сервис '$SERVICE_NAME'..."

SERVICES_RESPONSE=$(curl -s \
  -H "Authorization: Bearer $RENDER_API_KEY" \
  "https://api.render.com/v1/services?name=$SERVICE_NAME&limit=5")

SERVICE_ID=$(echo "$SERVICES_RESPONSE" \
  | python3 -c "import sys,json; s=json.load(sys.stdin); print(s[0]['service']['id'] if s else '')" 2>/dev/null)

if [ -z "$SERVICE_ID" ]; then
  echo "⚙️   Сервис не найден — создаём новый Static Site..."

  CREATE_RESPONSE=$(curl -s -X POST \
    -H "Authorization: Bearer $RENDER_API_KEY" \
    -H "Content-Type: application/json" \
    -d "{
      \"type\": \"static_site\",
      \"name\": \"$SERVICE_NAME\",
      \"ownerId\": \"$OWNER_ID\",
      \"repo\": \"$REPO_URL\",
      \"branch\": \"$BRANCH\",
      \"staticSiteDetails\": {
        \"publishPath\": \"/\"
      }
    }" \
    "https://api.render.com/v1/services")

  echo "    Raw: $CREATE_RESPONSE" # debug

  SERVICE_ID=$(echo "$CREATE_RESPONSE" \
    | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('id', d.get('service',{}).get('id','')))" 2>/dev/null)

  if [ -z "$SERVICE_ID" ]; then
    echo "❌  Не удалось создать сервис. Ответ Render:"
    echo "$CREATE_RESPONSE"
    exit 1
  fi

  echo "✅  Сервис создан: $SERVICE_ID"
else
  echo "✅  Сервис найден: $SERVICE_ID"
fi

echo ""
echo "🚀  Запускаем деплой..."

DEPLOY_RESPONSE=$(curl -s -X POST \
  -H "Authorization: Bearer $RENDER_API_KEY" \
  -H "Content-Type: application/json" \
  "https://api.render.com/v1/services/$SERVICE_ID/deploys")

DEPLOY_ID=$(echo "$DEPLOY_RESPONSE" \
  | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('id',''))" 2>/dev/null)

if [ -z "$DEPLOY_ID" ]; then
  echo "❌  Не удалось запустить деплой. Ответ Render:"
  echo "$DEPLOY_RESPONSE"
  exit 1
fi

echo "📦  Deploy ID: $DEPLOY_ID"
echo ""
echo "⏳  Ждём завершения..."

for i in $(seq 1 40); do
  sleep 5
  STATUS=$(curl -s \
    -H "Authorization: Bearer $RENDER_API_KEY" \
    "https://api.render.com/v1/services/$SERVICE_ID/deploys/$DEPLOY_ID" \
    | python3 -c "import sys,json; print(json.load(sys.stdin).get('status','unknown'))" 2>/dev/null)

  echo "   [$((i*5))s] $STATUS"

  if [ "$STATUS" = "live" ]; then
    echo ""
    echo "🎉  Готово!"
    echo "🌐  https://$SERVICE_NAME.onrender.com"
    exit 0
  fi

  if [ "$STATUS" = "failed" ] || [ "$STATUS" = "canceled" ]; then
    echo ""
    echo "❌  Деплой завершился с ошибкой: $STATUS"
    echo "    Логи: https://dashboard.render.com/static/$SERVICE_ID/deploys/$DEPLOY_ID"
    exit 1
  fi
done

echo ""
echo "⚠️   Таймаут — деплой ещё идёт."
echo "    https://dashboard.render.com"