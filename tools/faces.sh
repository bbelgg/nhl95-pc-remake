#!/bin/zsh
# Faces for the HD players, from photos. Needs macOS: its Vision framework finds the face.
#
#   tools/faces.sh add "First Last" photo.png [--skin '#e8b793'] [--hair '#3a2414'] 
#       [--beard none|stubble|moustache|goatee|full] [--length short|neck|long]   (his hair below the helmet)
#       [--helmet yes|no]   (whether he wears a helmet or a cap in the photo, which is then not painted on his
#       forehead. Without it that is found out)
#       [--card]   (the photo is for the goal card only: on the ice he gets a painted face in his own colors)
#   tools/faces.sh all <photo folder> <list>      (every man of a list, such as private/faces/1994-95.txt:
#       First Last|photo.png|hair color|length|beard, a line for each, and |yes or |no after it for --helmet)
#   tools/faces.sh remove "First Last"
#   tools/faces.sh list
#   tools/faces.sh names                          (every player in the rosters, as add and all want him written)
#
# With --pack ID after any of these it is about the skaters of one roster pack, installed or in private/packs: its
# names have their team, and the faces go into the pack (faces/ in its folder), for its teams only. "Greg Adams (NJ)"
# is only the one of that team; without a team all men of that name have the face.
#
# The name is the one in the game's rosters. Without --pack the result is in private/faces/, not in this repository: the
# pictures are made from other people's photos.
set -e
cd "$(dirname "$0")/.."
source=tools/faces/faces.swift
tool=tmp/faces/faces
if [[ ! -x $tool || $source -nt $tool ]]; then
	mkdir -p tmp/faces
	swiftc -O -module-cache-path tmp/faces/cache "$source" -o "$tool"
	rm -rf tmp/faces/cache
fi
pack=()
words=()
while (( $# )); do
	if [[ $1 == --pack ]]; then
		[[ -n $2 ]] || { print -u2 "--pack needs the ID of a pack."; exit 1 }
		pack=(--pack "$2")
		shift 2
	else
		words+=("$1")
		shift
	fi
done
set -- "${words[@]}"
if (( ! $#pack )); then
	mkdir -p private/faces
	touch private/faces/.gdignore      # Godot must not import them: they would be packed into every build
elif [[ -d private/packs/$pack[2] || $pack[2] == $PWD/private/packs/* ]]; then
	folder=private/packs/${pack[2]#$PWD/private/packs/}
	mkdir -p "$folder/faces"
	touch "$folder/faces/.gdignore"
fi
if [[ $1 == all ]]; then
	while IFS='|' read -r name photo hair length beard helmet; do
		[[ -z $name || $name == \#* ]] && continue
		"$tool" add "$name" "$2/$photo" --hair "$hair" --length "$length" --beard "$beard" ${helmet:+--helmet $helmet} $pack </dev/null || print -u2 "Left out: $name"
	done < "$3"
	exit
fi
exec "$tool" "$@" $pack
