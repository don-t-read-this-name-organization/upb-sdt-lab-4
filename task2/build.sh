cd puml
plantuml -tsvg *.puml
cp *.svg ../diagrams
cd ..
typst compile task2.typ
