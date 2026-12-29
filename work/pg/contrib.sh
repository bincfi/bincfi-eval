#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause
source ~/bincfi-eval/env.sh
export LD_LIBRARY_PATH=$R/usr/lib/x86_64-linux-gnu
if [ "$1" = cfi ]; then BIN=$EV/pgcfi/usr/lib/postgresql/16/bin; else BIN=$R/usr/lib/postgresql/16/bin; fi
W=$EV/work/pg; C=$W/postgresql-16.16/contrib; PR=$W/postgresql-16.16/src/test/regress/pg_regress
O=$W/contrib-$1; rm -rf $O; mkdir -p $O
for m in hstore pgcrypto pg_trgm ltree cube earthdistance citext btree_gist btree_gin intarray tablefunc fuzzystrmatch unaccent pageinspect amcheck bloom seg isn lo pgstattuple pg_buffercache dict_int dict_xsyn tsm_system_rows tsm_system_time uuid-ossp postgres_fdw dblink pg_visibility pgrowlocks xml2 tcn sslinfo file_fdw; do
  [ -d $C/$m ] || continue
  grep -q '^NO_INSTALLCHECK' $C/$m/Makefile && continue
  T=$(make -s -C $C/$m -f Makefile -f - print-regress <<<'print-regress: ; @echo $(REGRESS)' 2>/dev/null)
  [ -z "$T" ] && continue
  OPTS=$(make -s -C $C/$m -f Makefile -f - print-opts <<<'print-opts: ; @echo $(REGRESS_OPTS)' 2>/dev/null)
  (cd $C/$m && $PR --inputdir=$C/$m --outputdir=$O/$m --bindir=$BIN --host=$W/data-$1.sock --port=$2 --user=postgres --dbname=contrib_regression $OPTS $T > $O/$m.txt 2>&1)
  echo "$m $(grep -c '^ok' $O/$m.txt) ok $(grep -c '^not ok' $O/$m.txt) notok"
done
