define vw
	nvim -V1 -es -i NONE +"$(1) | wq"
endef

DB = db/zh.bin db/en.bin db/py.bin
DICTS = $(wildcard dicts/rime_ice.*.dict.yaml) $(wildcard dicts/yu*.dict.yaml) dicts/custom_simple.dict.yaml dicts/other_kaomoji.dict.yaml

.PHONY: clean

all: package

lite: dist/sime.lua $(DB)
	tar cJvf dist/lite-sime.tar.xz dist/sime.lua $(DB)
	rm dist/sime.lua

full: dist/sime.lua $(DB) build.lua $(DICTS)
	cp build.lua dist/
	tar cJvf dist/full-sime.tar.xz dist/sime.lua dist/build.lua $(DICTS) $(DB)
	rm dist/sime.lua dist/build.lua

package: lite

db/:
	mkdir db

db/zh.bin db/en.bin db/br.bin db/cn.bin db/py.bin: db/ build.lua $(DICTS) dicts/new-yulight.txt dicts/total.txt
	nvim -ll build.lua

dist/:
	mkdir dist

clean:
	rm dist/* db/*

dist/sime.lua: dist-sime

dist-sime: sime.lua nvim-sime.lua dist/
	cat sime.lua nvim-sime.lua > dist/sime.lua
	$(call vw,/^return {/ | d 14 | execute 'g/^\s*--/d' | execute 'g/^$$/d' | /^local function simeDebug(\.\.\.)/ | d 8 | execute 'g/simeDebug/d' | /^local function Module()/ | d 3 | execute '%s/Module()/{}/' ) dist/sime.lua
