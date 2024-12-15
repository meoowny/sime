all: package

light: sime.lua nvim-sime.lua yuhao.txt dist/
	tar czvf dist/light-sime.tar.gz sime.lua nvim-sime.lua yuhao.txt

lite: sime.lua dist/sime.lua lite.txt
	if [ -e db ]; then rm -r db/; fi
	mkdir db
	nvim -ll sime.lua d lite.txt db/
	tar cJvf dist/lite-sime.tar.xz dist/sime.lua lite.txt db/
	rm dist/sime.lua

package: lite

db/:
	mkdir db

db/trie.base db/trie.check: db/ yuhao.txt
	nvim -ll sime.lua d yuhao.txt db

dist/:
	mkdir dist

clean:
	rm dist/*

dist/sime.lua: dist-sime

dist-sime: sime.lua nvim-sime.lua dist/
	cat sime.lua nvim-sime.lua > dist/sime.lua
	nvim -es -i NONE +"/^return {/ | d 9 | .m 1 | /^local Sime = require/ | d 5 | wq" dist/sime.lua
