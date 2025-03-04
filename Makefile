all: package

lite: dist/sime.lua db/zh.bin db/en.bin db/br.bin db/cn.bin
	tar cJvf dist/lite-sime.tar.xz dist/sime.lua db/zh.bin db/en.bin
	rm dist/sime.lua

package: lite

db/:
	mkdir db

db/zh.bin db/en.bin db/br.bin db/cn.bin: db/ dicts/ build.lua
	nvim -ll build.lua

dist/:
	mkdir dist

clean:
	rm dist/* db/*

dist/sime.lua: dist-sime

dist-sime: sime.lua nvim-sime.lua dist/
	cat sime.lua nvim-sime.lua > dist/sime.lua
	nvim -V1 -es -i NONE +"/^return {/ | d 16 | wq" dist/sime.lua
	#
	nvim -V1 -es -i NONE +"execute 'g/^\s*--/d' | execute 'g/^$$/d' | wq" dist/sime.lua
	#
	nvim -V1 -es -i NONE +"/^local function simeDebug(\.\.\.)/ | d 8 | wq" dist/sime.lua
	#
	nvim -V1 -es -i NONE +"execute 'g/simeDebug/d' | wq" dist/sime.lua
	#
