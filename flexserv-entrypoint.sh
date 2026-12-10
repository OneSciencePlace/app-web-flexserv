#!/bin/sh
set -e

exec /app/flexserv/bin/flexserv-gateway \
  --manage-backend \
  --backend-kind \
  transformers \
  --backend-default-model "${FLEXSERV_MODEL:-Qwen/Qwen3.5-0.8B}" \
  --backend-default-embedding-model "${FLEXSERV_EMBEDDING_MODEL:-Qwen/Qwen3-Embedding-0.6B}" \
  --port "${FLEXSERV_PORT:-8080}" \
  --backend-port "${GATEWAY_BACKEND_PORT:-8081}" \
  --backend-host 0.0.0.0 \
  --backend-device auto \
  --backend-dtype "${FLEXSERV_DTYPE:-auto}" \
  --backend-attn-implementation "${FLEXSERV_ATTN_IMPL:-sdpa}" \
  --backend-model-timeout "${FLEXSERV_MODEL_TIMEOUT:-86400}" \
  --backend-quantization "${FLEXSERV_QUANTIZATION:-none}"
