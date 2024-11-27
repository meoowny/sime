all: package

light: sime.lua nvim-sime.lua yuhao.txt dist/
	tar czvf dist/light-sime.tar.gz sime.lua nvim-sime.lua yuhao.txt

lite: sime.lua lite-sime.lua lite.txt dist/
	if [ -e db ]; then rm -r db/; fi
	mkdir db
	nvim -ll sime.lua d lite.txt db/
	tar czvf dist/lite-sime.tar.gz sime.lua lite-sime.lua lite.txt db/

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
