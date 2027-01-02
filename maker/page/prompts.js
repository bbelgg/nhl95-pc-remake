// What an AI assistant is asked, filled in with the pack's own teams. The long versions are in docs/GET-MORE.md; a test compares them.

export const colorPrompt = (pack, teams) => `Find out what the home and the road uniform of each hockey team below looked like, and describe them for a game.

League and season: ${pack.info.name || 'LEAGUE, SEASON'}
Teams, with the code I use:
${teams.map((t) => `- ${t.name}: ${t.code}`).join('\n')}

Work from the uniforms, not from the logo. For each team find a picture of the whole home uniform and of the whole road uniform of
that very season, from at least two sources: a uniform database or drawing, and photos from games. Watch for these mistakes:
- Which jersey was worn at home changes. The NHL wore white or a light color at home from 1970-71 to 2002-03, and dark since.
- Jerseys, pants and helmets change in different years. Alternate, anniversary and throwback jerseys do not count.
- Photos shift colors. Take the shade from an official color code or a clean drawing, and use photos for what is where.

For both uniforms give the color of these eight parts, in this order, as six hex digits without #:
1. body: the main color of the jersey
2. shoulders: the yoke; the same as the body if there is none
3. sleeves: the main color of the arms between shoulder and stripes; often the same as the body
4. stripe: the widest stripe at the waist and on the sleeves
5. second stripe: the next one, or its edges
6. helmet
7. pants
8. socks: their main color, not the stripes
Use the same hex value for the same cloth everywhere. White is f8fafc and black is 23252c.

Also choose for each team:
- stripe, the pattern at the waist: BAND (one wide band), SPLIT (two bands apart), EDGED (a wide band with thin edges),
  DOUBLE (two thin lines), CUFF (at the very end of the sleeves and the bottom), ANGLED (slanting)
- pads, for the goalie: RAILS, BARS, SLASH, CHEVRON, PANEL or STACK, as you like
- leather, the main color of the goalie's pads

Answer with
1. a table: team, home uniform in words, road uniform in words, sources, and how sure you are of each of the eight parts;
2. JSON in exactly this form, all teams in one object:
"CODE": {"stripe": "EDGED", "pads": "RAILS", "leather": "ece7dc",
  "home": ["body", "shoulders", "sleeves", "stripe", "second", "helmet", "pants", "socks"],
  "road": ["body", "shoulders", "sleeves", "stripe", "second", "helmet", "pants", "socks"]}
Say "not sure" where you are not, rather than guessing.
`;

export const logoPrompt = (pack, teams) => `Find the official logo file of each hockey team listed below, for a private hobby project.

The season is: ${pack.info.name || 'SEASON'}
The teams, with the file name I need:
${teams.map((t) => `- ${t.name}: ${t.code}`).join('\n')}

What I need for each:
- The logo on the front of the jersey in that season. Not an anniversary logo, a wordmark or a later or earlier version.
- The original artwork: SVG if there is one, else PNG with at least 512 pixels on the longer side. No JPG.
- A transparent background, not a white box and not a drawn checkerboard. Cropped close to the logo.
- If the team has an official version for dark backgrounds, that too, with -dark at the end of the name.
Never draw, trace, generate or recolor a logo. If you find no real file, say so and leave the team out.
Best sources: the team's or league's own site and media pages, then Wikipedia and Wikimedia Commons.

Give me direct links and the file names, and a table: team, file name, page it came from, the years the logo was used, its size, anything you are unsure of.
`;

export const facePrompt = (pack, men) => `Find one real photo of the face of each hockey player listed below, for a private hobby project.

The season is: ${pack.info.name || 'SEASON'}
The players, spelled as I need them back:
${men.map(([team, m]) => `- ${m.first} ${m.last} (${team.name})`).join('\n')}

Any real photo of his face is better than none. Look for one from that very season first. If there is none, take the
one closest to it in age, from any year, also from after his career. Say in the table which year it is from.

This must always be true:
- It is the right man. Check the team and the years, as players share names. If you are not sure, leave him out.
- It is a real photo, and both his eyes show.

Between photos of about the same age, choose by this:
- From the front: both eyes and both ears about equally visible. Not from the side, not looking down.
- No helmet, visor, cage, cap or sunglasses. The forehead and hairline show. The mouth is closed or nearly.
- Even light, no hard shadow across the face.
- The larger one: best when the eyes are 60 pixels apart or more. The head alone may be a crop of a larger photo.
- Best sources: the team's or league's portrait photos, then hockey cards with a portrait, then interviews.
  Prefer a freely licensed one, such as on Wikimedia Commons, when it is as good.
Never generate, redraw, retouch or enlarge a face with AI. If there is no photo of him at all, say so and leave him out.

Give me a direct link to each picture and the file name to save it under, which is his name as above without the team: First Last.jpg
Add a table: player, page where the photo is, its year, its license or owner, anything you are unsure of.
Last, for each of them a line in exactly this form and nothing else in it: player,hair,length,beard
${HAIR}
`;

const HAIR = `hair: black, dark, brown, light, blond, red or gray. The color in daylight. Under a helmet look at his eyebrows, sideburns and neck.
length: his hair below a helmet: short, neck or long.
beard: none, stubble, moustache, goatee or full. A shadow is not a beard.`;
// With the pictures of "Save the heads with their names"
export const hairPrompt = () => `These sheets show heads of hockey players with their names. Describe the hair and beard of each of them.
${HAIR}
Then list, apart from that, whose face is behind a cage, blurred, in colored light or a drawing, and who cannot be the man of that name in that season.
Do not guess: leave a man out if you cannot see it. Answer as lines of: player,hair,length,beard
`;

export const numberPrompt = (pack) => `Fill in the column number in the attached numbers.csv: the jersey number each man wore for that team in ${pack.info.name || 'SEASON'}.

- A number belongs to a man, a team and a season. Do not take one from another season or another club.
- If he had two in that season, take the one of most games and say so in source.
- Write in source where it is from. Look in a second source for everyone you can, and for every two men of a team with the same number.
- Leave it empty if you do not find it. Never guess.
- Respect each site's robots.txt and terms.
Change no other column. Then tell me which are empty, and which have one source only.

If you cannot give me a file, answer with its lines, in exactly this form: team,first,last,position,number,source
`;

export const copy = async (text) => {
	try {
		await navigator.clipboard.writeText(text);
		return true;
	} catch {
		return false;
	}
};
