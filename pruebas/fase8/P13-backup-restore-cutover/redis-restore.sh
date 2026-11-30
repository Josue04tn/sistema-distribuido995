#!/bin/sh
set -e
export REDISCLI_AUTH="$REDIS_PASSWORD"
redis-cli DEL qa:995:restore:cache > /dev/null
redis-cli --raw GET store:products:cheapest > /tmp/qa995-cache.json
wc -c /tmp/qa995-cache.json
redis-cli SET qa:995:restore:cache "$(cat /tmp/qa995-cache.json)"
redis-cli --raw GET qa:995:restore:cache | wc -c
redis-cli DEL qa:995:restore:cache
rm -f /tmp/qa995-cache.json
