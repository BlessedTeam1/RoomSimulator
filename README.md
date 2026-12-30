Unknown Level
<img width="883" height="402" alt="image" src="https://github.com/user-attachments/assets/28d3ab28-6fb3-471e-9e69-772264384836" />

> A first-person Backrooms horror prototype built in \*\*Godot 4.7\*\*. Endless, fogged, liminal rooms with a retro pixelated look.
About
Unknown Level is a solo project made as part of my game development studies at Lodz University of Technology. The goal is to build an atmospheric, procedurally generated Backrooms experience: you wake up in a place that should not exist, and the only way forward is deeper.
Status: work in progress (prototype).
Features
Modular room system: rooms built from reusable `Wall` and `Room` scenes (8x8x3 m, four doorways) with several variants (`Room`, `Room2`, `Room3`)
Atmosphere: `WorldEnvironment` with dark background and volumetric-style fog
Retro look: full-screen pixelate shader
First-person player controller
Main menu: New Game, Settings, Exit
Roadmap
[^] Infinite procedural level generation (scattered rooms at varied heights)
[^] Fog tuning: soft near range, hard far range
[^] Inventory
[ ] Quest / objectives HUD ("Level: X" + objective list)
[ ] Sound design and ambience
[ ] More room variants and level themes
Tech
	
Engine	Godot 4.7
Renderer	Forward+
Language	GDScript
Platform	Windows / Linux
Project structure
```
res://
├── Main.tscn          # main scene
├── player.gd          # player controller
├── Rooms/             # Room.tscn and variants
├── Shaders/           # post-process shaders
└── images/            # screenshots for this README
```
Running the project
Install Godot 4.7 (standard build, GDScript).
Clone the repository:
```
   git clone https://github.com/BlessedTeam1/\[REPO\_NAME].git
   ```
Open Godot, click Import, and select `project.godot`.
Press F5 to run.
Controls
Key	Action
W A S D	Move
Mouse	Look
Esc	Pause / menu
(Update this table to match your actual input map.)
Credits
Pixelate shader: godotlearning.com (CC0)
Everything else: created by Hlib Dovbush
Author
Hlib Dovbush: GitHub | dovbushvalerich@gmail.com
