all: package

light: sime.lua trie.lua yuhao.txt dist/
	tar czvf dist/light-sime.tar.gz sime.lua trie.lua yuhao.txt

package: sime.lua trie.lua yuhao.txt db/trie.base db/trie.check dist/
	tar czvf dist/sime.tar.gz sime.lua trie.lua yuhao.txt db/

db/trie.base: yuhao.txt
	nvim -ll trie.lua yuhao.txt db

dist/:
	mkdir dist

clean:
	rm dist/*
