all: package

light: sime.lua trie.lua farray.lua init.lua build_db.lua yuhao.txt dist/
	tar czvf dist/light-sime.tar.gz sime.lua trie.lua farray.lua init.lua build_db.lua yuhao.txt

package: sime.lua trie.lua farray.lua yuhao.txt build_db.lua init.lua db/trie.base db/trie.check dist/
	tar czvf dist/sime.tar.gz sime.lua trie.lua farray.lua yuhao.txt build_db.lua init.lua db/

db/trie.base: yuhao.txt
	nvim -ll build_db.lua

dist/:
	mkdir dist

clean:
	rm dist/*
