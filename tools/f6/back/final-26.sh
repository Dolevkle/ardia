bad=0
bash tools/f6/back/film.sh || bad=1
bash tools/f6/back/compare.sh || bad=1
exit $bad
