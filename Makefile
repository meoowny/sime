all: package

light: sime.lua nvim-sime.lua yuhao.txt dist/
	tar czvf dist/light-sime.tar.gz sime.lua nvim-sime.lua yuhao.txt

package: sime.lua nvim-sime.lua yuhao.txt db/trie.base db/trie.check dist/
	tar czvf dist/sime.tar.gz sime.lua nvim-sime.lua yuhao.txt db/

db/:
	mkdir db

db/trie.base db/trie.check: db/ yuhao.txt
	nvim -ll sime.lua d yuhao.txt db

dist/:
	mkdir dist

clean:
	rm dist/*
