---
name: godot-4-klubovna
description: >-
  Architektura, rendering (Forward+ / AgX), striktně typovaný GDScript 4.x, modulární postavy,
  SpringBoneSimulator3D a LookDev postup pro projekt Klubovna v Godotu 4.7.2.
  Použij při každé tvorbě nebo úpravě Godot scén, skriptů, Resource souborů a 3D prezentace.
---

# Godot 4.7.2 – Klubovna Architecture & Engineering Standards

Tato skill definuje závazné technické, architektonické a vizuální standardy pro vývoj hry **KLUBOVNA** v enginu **Godot 4.7.2**.

## 1. Engine & Rendering (Desktop PC)

- **Verze a renderer:** Godot **4.7.2**, renderer **`Forward+`**.
- **Tonemapping:** Vždy používat **`AgX`** (`Environment.tonemap_mode = Environment.TONE_MAPPER_AGX`).
- **Cílová platforma:** Primárně **Desktop PC** – nekompromituj vizuální kvalitu mobilními omezeními; využívej plnou kvalitu stínů, **Subsurface Scattering (SSS)** a dynamických světel pro teplý vinylový/klubovnový vzhled.

## 2. GDScript 4.x konvence

- **Striktní statické typování** je povinné pro všechny proměnné, parametry funkcí, konstanty i návratové hodnoty:
  ```gdscript
  class_name CharacterVisualController
  extends Node3D

  @export var appearance: CharacterAppearance
  @onready var skeleton: Skeleton3D = %GeneralSkeleton

  var speed: float = 2.0

  func set_move_speed(new_speed: float) -> void:
      speed = maxf(new_speed, 0.0)
  ```
- **Moderní syntaxe Godot 4.x:**
  - Používej `@export`, `@onready`, `instantiate()`, `super()`, typované kolekce (`Array[Node3D]`, `Dictionary[StringName, Resource]`), signály přes `.connect(...)` a `.emit(...)`.
  - Nepoužívej zastaralé Godot 3 konstrukce ani netypované proměnné (`var x = ...` bez typu, `:=` používej jen tam, kde je typ zcela jednoznačný a staticky odvoditelný).

## 3. Architektura (připraveno na budoucí multiplayer)

Udržuj tvrdé oddělení zodpovědností do tří vrstev:

1. **Data (`godot/resources/`):**
   - Custom `Resource` soubory (např. `CharacterAppearance`, definice doplňků, barevných palet, parametrů postavy).
   - Čistě datové kontejnery bez vazby na uzly scény – snadno serializovatelné a synchronizovatelné po síti.
2. **Logika (`godot/scripts/core/`):**
   - Čisté stavové stroje (State Machines), pravidla a herní simulace **bez přímé vazby na 3D uzly** (`MeshInstance3D`, `AnimationPlayer`, materiály apod.).
   - Komunikace směrem k prezentaci probíhá přes signály a deterministické datové stavy.
3. **Prezentace (`godot/scenes/`, `godot/scripts/character/`):**
   - 3D scény, rigy, animace, efekty a vizuální reakce.
   - Prezentace pouze čte data z `Resource` a reaguje na stavové změny z logické vrstvy.

## 4. Modulární postavy a fyzika („Pružní a živí“)

- **Modulární vzhled a doplňky:**
  - Výměnné části (čepice, vlasy, brýle, doplňky) připojuj čistě přes **`BoneAttachment3D`** nebo přes **sdílenou kostru `Skeleton3D`** (odpovídající `SkeletonProfileHumanoid`).
  - Výběr, viditelnost a materiály modulárních částí musí být vždy řízeny daty z příslušného `Resource` (např. `CharacterAppearance`).
- **Sekundární pružný pohyb:**
  - Pro živou, pružnou odezvu (hlava, čepice, šňůrky mikiny, horní část těla) používej nativní Godot 4 uzel **`SpringBoneSimulator3D`**.
  - **Žádný chaotický ragdoll:** Nepoužívej nekontrolovanou ragdoll fyziku pro běžné chování či reakce postav; pohyb musí zůstat stylizovaný, pružný a čitelný.

## 5. LookDev pravidlo

- Každý nový nebo upravený 3D asset (`godot/assets/characters/`, `godot/assets/props/`) se **vždy nejprve ověřuje** v dedikované testovací scéně:
  - **`godot/scenes/lookdev/character_lookdev.tscn`**
- LookDev scéna poskytuje stabilní studiové/klubovnové osvětlení s tonemappingem **AgX**, aby bylo možné konzistentně porovnávat siluetu, materiály (Soft Plastic / Clay + SSS kůže), měřítko (`1 u = 1 m`), napojení modulárních doplňků a chování `SpringBoneSimulator3D` proti referencím v `docs/references/`.
