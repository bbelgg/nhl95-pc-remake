#!/bin/zsh
# Faces for the HD players, from photos. Needs macOS: its Vision framework finds the face.
#
#   tools/faces.sh add "First Last" photo.png [--skin '#e8b793'] [--hair '#3a2414'] 
#       [--beard none|stubble|moustache|goatee|full] [--length short|neck|long]   (his hair below the helmet)
#   tools/faces.sh all <photo folder> <list>      (every man of a list, such as private/faces/1994-95.txt:
#       First Last|photo.png|hair color|length|beard, a line for each)
#   tools/faces.sh remove "First Last"
#   tools/faces.sh list
#   tools/faces.sh names                          (every player in the rosters, as add and all want him written)
#
# The name is the one in the game's rosters. The result is in private/faces/, not in this repository: the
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
if [[ $1 == all ]]; then
	mkdir -p private/faces
	touch private/faces/.gdignore
	while IFS='|' read -r name photo hair length beard; do
		[[ -z $name || $name == \#* ]] && continue
		"$tool" add "$name" "$2/$photo" --hair "$hair" --length "$length" --beard "$beard" </dev/null || print -u2 "Left out: $name"
	done < "$3"
	exit
fi
mkdir -p private/faces
touch private/faces/.gdignore      # Godot must not import them: they would be packed into every build
exec "$tool" "$@"
