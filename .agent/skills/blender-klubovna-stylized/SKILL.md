---
name: blender-klubovna-stylized
description: >-
  Standardy pro stylizované 3D modelování, materiály (Vinyl Toy / Bean), rigování,
  export .glb do Godotu 4 a vizuální kontrolu v Blenderu 5.3 přes MCP pro projekt Klubovna.
  Použij při každém modelování, shadingu, rigování nebo exportu postav a rekvizit v Blenderu.
---

# Blender 5.3 – Klubovna Stylized Asset Pipeline

Tato skill definuje závazný vizuální styl, materiálové parametry, technické standardy exportu `.glb` do Godotu 4.7.2 a povinný vizuální feedback loop pro projekt **KLUBOVNA**.

## 1. Struktura pracovních složek

- `blender/scripts/` – parametrické Python (`bpy`) generátory pro Blender
- `blender/characters/` – zdrojové `.blend` soubory postav
- `blender/props/` – zdrojové `.blend` soubory rekvizit a prostředí
- `blender/renders/` – kontrolní náhledy ze 3 úhlů (`front`, `side`, `three_quarter`)
- `docs/references/` – referenční vizuály pro LookDev (např. `target_lookdev.jpg`)
- Exportované `.glb` soubory směřují do `godot/assets/characters/` nebo `godot/assets/props/`.

## 2. Vizuální styl (Vinyl Toy / Bean – NE low-poly flat)

- **Estetika:** Měkké, zaoblené stylizované 3D tvary inspirované hrou *Dear Passengers* a vinylovými figurkami (Vinyl Toy / Bean).
- **ZÁKAZ `Shade Flat`:** Nikdy nepoužívej `Shade Flat` ani tvrdě facetovaný low-poly styl.
- **Topologie a vyhlazení:**
  - Vždy buduj čistou **quad topologii** (žádné chaotické n-gony na zakřivených plochách).
  - Používej modifikátor **`Subdivision Surface`** (úroveň `1–2` pro viewport i render/export podle požadované hladkosti siluety).
  - Vždy nastav **`Shade Smooth`**.
- **Obličeje:**
  - Stojí na výrazných **samostatných kulatých očních bulvách**, **samostatném obočí a víčkách** a čistých, čitelných proporcích.
  - Oddělené geometrické prvky obličeje umožňují čisté výrazy, blikání a snadnou modulární úpravu.

## 3. Materiály (PBR Soft Plastic / Clay)

- Používej uzel **`Principled BSDF`** laděný do saténově-matného povrchu (měkký plast / hlína / vinyl):
  - `Roughness`: **`0.45–0.70`**
  - `Specular IOR Level`: **`0.35–0.50`**
- **Kůže:** Nastav jemný **Subsurface Scattering (SSS)** v rozumné míře pro stylizovaný teplý a měkký vzhled (vyhni se přehnanému voskovému prosvítání).
- Materiály drž čistě glTF-kompatibilní, aby se bez problémů přenesly do Godot 4 Forward+ (`StandardMaterial3D` + AgX).

## 4. Technické standardy pro export `.glb` do Godotu 4

### Měřítko, orientace a origin
- **Měřítko:** `1 jednotka = 1 metr` (`scene.unit_settings.scale_length = 1.0`).
- **Orientace:** Postava (a orientované rekvizity) musí vždy hledět směrem **`-Y`**.
- **Origin:** Přesně na **`(0, 0, 0)`** na spodním středu objektu/postavy (chodidla nebo základna leží přesně na rovině `Z = 0`).
- **Transformace:** Před exportem vždy aplikuj **`Apply All Transforms`** (Location/Rotation/Scale), u rigovaných objektů opatrně bez rozbití rig vazeb (Armature a mesh musí mít čisté `Scale = (1, 1, 1)` a `Rotation = (0, 0, 0)`).

### Konvence kostí (`SkeletonProfileHumanoid`)
- Názvy kostí musí striktně respektovat anglické konvence Godot **`SkeletonProfileHumanoid`**:
  - **Trup a hlava:** `Hips`, `Spine`, `Chest`, `UpperChest` (dle potřeby), `Neck`, `Head`
  - **Levá horní končetina:** `LeftShoulder`, `LeftUpperArm`, `LeftLowerArm`, `LeftHand`
  - **Pravá horní končetina:** `RightShoulder`, `RightUpperArm`, `RightLowerArm`, `RightHand`
  - **Levá dolní končetina:** `LeftUpperLeg`, `LeftLowerLeg`, `LeftFoot`, `LeftToes`
  - **Pravá dolní končetina:** `RightUpperLeg`, `RightLowerLeg`, `RightFoot`, `RightToes`
- **Vlivy kostí (Skinning):** Maximálně **4 vlivy kostí na jeden vertex** (`Limit Total = 4` a normalizace vah před exportem).

### Exportní nastavení `bpy.ops.export_scene.gltf`
```python
bpy.ops.export_scene.gltf(
    filepath=output_path,
    export_format='GLB',
    export_yup=True,
    export_apply=True,          # POZOR: u objektů se Shape Keys aplikuj modifikátory šetrně předem, aby Shape Keys zůstaly zachovány!
    export_def_bones=True,      # Export Deformation Bones only
    export_animations=True,
    export_skinning=True,
    export_all_influences=False # Max 4 vlivy kostí na vertex
)
```
> **Důležité pravidlo pro Shape Keys:** Pokud mesh obsahuje Shape Keys (např. výrazy obličeje / mrkání), `export_apply=True` může Shape Keys zahodit nebo kolidovat s neaplikovanými modifikátory. Modifikátory (např. `Subdivision Surface`) vždy aplikuj způsobem, který **zachová všechny Shape Keys** (a ověř jejich přítomnost v exportovaném `.glb`).

## 5. Povinný vizuální feedback loop

Po **každém** modelovacím, proporčním nebo materiálovém kroku:
1. Pořiď náhled přímo z Blenderu pomocí MCP (`look` / `get_viewport_screenshot`) nebo rychlým **EEVEE renderem** uloženým do `blender/renders/`.
2. Náhled musí vždy pokrývat **3 povinné úhly**:
   - `front` (čelně proti `-Y`)
   - `side` (z boku)
   - `three_quarter` (tříčtvrteční pohled)
3. Zkontroluj plynulost siluety, nepřítomnost flat facet, čitelnost očí a obličeje, správné usazení na `Z = 0` a povrchové materiály proti referencím v `docs/references/`.
4. **Bez vizuálního ověření ze všech 3 úhlů nikdy neoznačuj modelovací ani materiálový úkol za hotový.**
