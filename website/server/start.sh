#!/bin/sh
# Runs from nginx's /docker-entrypoint.d. The Mac site stays up even if this process stops.
(
  while :; do
    su -s /bin/sh nginx -c 'DIST=/usr/share/nginx/html exec node /opt/pocket/pocket.mjs'
    sleep 2
  done
) &
