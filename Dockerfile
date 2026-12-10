FROM zhangwei217245/flexserv-transformers:1.4.6

ENV PUB_MODEL_REPO=/app/models/public
ENV PRI_MODEL_REPO=/app/models/private
ENV FLEXSERV_BACKEND_TYPE=transformers
ENV FLEXSERV_VENV=/app/venvs/flexserv
ENV BACKEND_TRUST_REMOTE_CODE=false
ENV BACKEND_CONTINUOUS_BATCHING=false
ENV USER=flexserv
ENV USERNAME=flexserv
ENV TORCHINDUCTOR_CACHE_DIR=/tmp/torch_inductor_cache

EXPOSE 8080
USER 1000:1000

USER root

COPY flexserv-entrypoint.sh /usr/local/bin/flexserv-entrypoint.sh
RUN chmod +x /usr/local/bin/flexserv-entrypoint.sh

USER ${USERNAME}

HEALTHCHECK --interval=30s --timeout=10s --start-period=180s --retries=5 \
  CMD /bin/sh -lc 'if [ -n "${GATEWAY_TLS_CERT}" ] && [ -n "${GATEWAY_TLS_KEY}" ]; then curl -kfsS https://localhost:${GATEWAY_PORT:-8080}/healthz/ready || curl -kfsS https://localhost:${GATEWAY_PORT:-8080}/v1/flexserv/health; else curl -fsS http://localhost:${GATEWAY_PORT:-8080}/healthz/ready || curl -fsS http://localhost:${GATEWAY_PORT:-8080}/v1/flexserv/health; fi'

ENTRYPOINT ["/usr/local/bin/flexserv-entrypoint.sh"]
