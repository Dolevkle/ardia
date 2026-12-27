bad=0
bash tools/f6/back/extra.sh || bad=1
mkdir -p target/film/extra; mv target/film/*.txt target/film/extra/
bash tools/f6/back/compare.sh || bad=1
exit $bad
