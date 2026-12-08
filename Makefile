# Build: Open COBOL ESQL (ocesql) precompiles EXEC SQL, then GnuCOBOL
# compiles. On z/OS the equivalent is the DB2 precompiler + BIND.
OCESQL   ?= ocesql
COBC     ?= cobc
OCLIB    ?= /usr/local/lib
OCCOPY   ?= /opt/ocesql/copy
COBFLAGS ?= -x -fstatic-call -I copybooks -I $(OCCOPY)
PROGRAMS  = LNPOST LNARREAR

all: $(addprefix bin/,$(PROGRAMS))

build/%.cob: src/%.cbl copybooks/*.cpy
	@mkdir -p build
	$(OCESQL) $< $@

bin/%: build/%.cob
	@mkdir -p bin
	$(COBC) $(COBFLAGS) -o $@ $< -L$(OCLIB) -locesql

db:
	./scripts/db_reset.sh

run: all
	./scheduler.sh jobs/LOANEOD.jobstream

test: all
	./tests/run_tests.sh

clean:
	rm -rf bin build work tests/work

.PHONY: all db run test clean
