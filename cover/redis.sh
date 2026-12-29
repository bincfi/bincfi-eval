# SPDX-License-Identifier: BSD-2-Clause
# cover/redis.sh -- Redis 7.0 (Ubuntu's redis-server and redis-tools): the scenarios of cover/valkey.sh, run on Redis.
# Valkey is the BSD-licensed fork of Redis 7.2; Ubuntu ships both, built the same way (jemalloc, the embedded Lua 5.1,
# OpenSSL TLS; the server binary is a link to redis-check-rdb). Same commands, same layout: only the product differs.
K=redis
source "$(dirname "${BASH_SOURCE[0]}")/valkey.sh"
