define vw
	nvim -V1 -es -i NONE +"$(1) | wq"
endef

all: package

lite: dist/sime.lua db/zh.bin db/en.bin db/br.bin db/cn.bin
	tar cJvf dist/lite-sime.tar.xz dist/sime.lua db/zh.bin db/en.bin db/py.bin
	rm dist/sime.lua

package: lite

db/:
	mkdir db

db/zh.bin db/en.bin db/br.bin db/cn.bin db/py.bin: db/ dicts/ build.lua
	nvim -ll build.lua

dist/:
	mkdir dist

clean:
	rm dist/* db/*

dist/sime.lua: dist-sime

dist-sime: sime.lua nvim-sime.lua dist/
	cat sime.lua nvim-sime.lua > dist/sime.lua
	$(call vw,/^return {/ | d 18 | execute 'g/^\s*--/d' | execute 'g/^$$/d' | /^local function simeDebug(\.\.\.)/ | d 8 | execute 'g/simeDebug/d') dist/sime.lua
