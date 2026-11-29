# Vecto - build rules
#
#   make            build/vecto.library and build/Vecto (stripped)
#   make test       the headless tests (vamos)
#   make size       sizes against the targets
#   make lint       register convention checks
#   make dist       build/dist/Vecto: the program, the library, docs, icons
#   make release    build/Vecto-VERSION.lha and .zip
#   make aminet     build/aminet/vecto.lha and vecto.readme
#   make clean
#
# The toolchain (vasm, vlink, the NDK 3.1, amitools) is Velox's: VELOX
# is its checkout (tools/bootstrap.sh there builds it).

VELOX   ?= ../velox
TOOLS   := $(VELOX)/tools/bin
NDK     := $(VELOX)/tools/ndk/Include_I
VASM    := $(TOOLS)/vasmm68k_mot
VLINK   := $(TOOLS)/vlink
PY      := python3

# 68000 code: Vecto runs on any Amiga with a TCP/IP stack
ASFLAGS := -Fhunk -m68000 -quiet -x -opt-allbra -I include -I build -I $(NDK)
LDFLAGS := -bamigahunk -Bstatic -s -sc -sd

# size targets in bytes (can be raised when a feature needs it)
LIB_BUDGET  := 12288
PROG_BUDGET := 24576

LIB_OBJ  := $(patsubst lib/%.s,build/lib/%.o,$(wildcard lib/*.s))
PROG_OBJ := $(patsubst src/%.s,build/src/%.o,$(wildcard src/*.s))
# the unit tests link the library's modules (not its entry points)
TEST_OBJ := $(filter-out build/lib/lib.o,$(LIB_OBJ))

.PHONY: all clean size test lint dist release aminet

all: build/vecto.library build/Vecto

build/vecto.library: $(LIB_OBJ)
	$(VLINK) $(LDFLAGS) -o $@ build/lib/lib.o $(TEST_OBJ)

build/Vecto: $(PROG_OBJ)
	$(VLINK) $(LDFLAGS) -o $@ build/src/main.o $(filter-out build/src/main.o,$^)

build/lib/%.o: lib/%.s lib/vxlib.i include/vecto.i | build/lib
	$(VASM) $(ASFLAGS) -I lib -o $@ $<

build/src/%.o: src/%.s src/prog.i include/vecto.i | build/src
	$(VASM) $(ASFLAGS) -I src -o $@ $<

build/vxtest: build/test/vxtest.o $(TEST_OBJ)
	$(VLINK) -bamigahunk -Bstatic -sc -sd -o $@ $^

build/test/vxtest.o: test/vxtest.s lib/vxlib.i include/vecto.i | build/test
	$(VASM) $(ASFLAGS) -I lib -o $@ $<

build/lib build/src build/test:
	mkdir -p $@

test: build/vxtest
	test/unit.sh

lint:
	$(PY) $(VELOX)/tools/lint.py lib/*.s src/*.s

size: all
	@s=$$(stat -c %s build/vecto.library); echo "vecto.library: $$s bytes ($$((s * 100 / $(LIB_BUDGET)))% of $(LIB_BUDGET))"
	@s=$$(stat -c %s build/Vecto); echo "Vecto: $$s bytes ($$((s * 100 / $(PROG_BUDGET)))% of $(PROG_BUDGET))"

VERSION := $(shell awk -F'"' '/^VERSION_STR/{getline; print $$2; exit}' src/prog.i)
DATE := $(shell awk -F'"' '/^VERSION_DATE/{getline; print $$2; exit}' src/prog.i)

# build/dist/Vecto and its drawer icon: the program, its icon, the
# library (in Libs, to copy to LIBS:; Vecto finds it there too), the
# read-me and Vecto.guide.  The icons are MagicWB's 8 colours.
dist: all
	rm -rf build/dist && mkdir -p build/dist/Vecto/Libs
	cp build/Vecto build/dist/Vecto/Vecto
	cp build/vecto.library build/dist/Vecto/Libs/
	cp include/vecto.i build/dist/Vecto/Libs/
	$(PY) $(VELOX)/tools/mkicon.py gfx/icon-mwb.png build/dist/Vecto/Vecto.info \
		"(URL=ftp://main.aminet.net/)" "(DRAWER=RAM:)" "(PUBSCREEN=Workbench)"
	$(PY) $(VELOX)/tools/mkicon.py --drawer $(VELOX)/gfx/drawer-mwb.png build/dist/Vecto.info
	cp README.md LICENSE build/dist/Vecto/
	sed -e 's/%VERSION%/$(VERSION)/g' -e 's/%DATE%/$(DATE)/g' docs/Vecto.guide >build/dist/Vecto/Vecto.guide
	$(PY) $(VELOX)/tools/mkicon.py --project SYS:Utilities/MultiView $(VELOX)/gfx/guide-mwb.png build/dist/Vecto/Vecto.guide.info

release: dist
	$(PY) $(VELOX)/tools/mklha.py build/Vecto-$(VERSION).lha build/dist/Vecto build/dist/Vecto.info
	cd build/dist && rm -f ../Vecto-$(VERSION).zip && $(PY) -m zipfile -c ../Vecto-$(VERSION).zip Vecto Vecto.info
	@ls -l build/Vecto-$(VERSION).lha build/Vecto-$(VERSION).zip

AMINET_SRC := lib src include tools docs test gfx Makefile README.md LICENSE CLAUDE.md
aminet: dist
	rm -rf build/aminet && mkdir -p build/aminet/stage/Vecto/Source
	cp -r build/dist/Vecto build/dist/Vecto.info build/aminet/stage/
	git archive HEAD -- $(AMINET_SRC) | tar -x -C build/aminet/stage/Vecto/Source
	$(PY) $(VELOX)/tools/mklha.py build/aminet/vecto.lha build/aminet/stage/Vecto build/aminet/stage/Vecto.info
	sed -e 's/@VERSION@/$(VERSION)/g' -e "s/@AUTHOR@/$$(git config user.name) ($$(git config user.email))/g" tools/aminet.readme >build/aminet/vecto.readme
	$(PY) $(VELOX)/tools/aminetcheck.py build/aminet/vecto.lha build/aminet/vecto.readme
	@ls -l build/aminet/vecto.lha build/aminet/vecto.readme

clean:
	rm -rf build
