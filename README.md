![shattered_sling](docs/banner.jpg)

# shattered_sling

Weapons on your back, chest and in your hand for ox_inventory.
Rifles hang on a 3D sling, a second rifle is carried in the left hand, and every draw, holster and swap has its own animation.

## Features

- Rifles, shotguns, LMGs and snipers on the back, SMGs on the chest
- 3D sling straps for male and female freemode peds that adjust to the clothes you wear
- With two rifles, the last used one is carried in the left hand and the other hangs on the back
- The rifle stays in the left hand while you use a pistol or stun gun
- The rifle is tucked under the arm while you reload the pistol
- Carry poses for standing, walking, running and crouching
- Animations for drawing, holstering, swapping and switching between slung weapons, with separate versions while moving
- Magazines, scopes, suppressors, grips and luxury skins show on the slung weapon
- Synced between players
- Hidden automatically in noclip, when invisible and in menus with their own camera
- 35 weapons set up, using GTA's own models

Pistols and melee weapons keep ox_inventory's own animations. Launchers, miniguns and small SMGs are not shown on the body, and weapon tints are not shown on slung weapons.

## Showcase

| Draw and holster | Switch weapons | Carry in the left hand |
| :---: | :---: | :---: |
| <img src="docs/draw.gif" width="200" alt="Drawing a rifle from the back and holstering it"> | <img src="docs/switch.gif" width="200" alt="Switching directly between two rifles"> | <img src="docs/walk.gif" width="200" alt="Walking with a rifle in the left hand"> |
| **Raise and lower** | **SMG on the chest** | **Sling with attachments** |
| <img src="docs/hand.gif" width="200" alt="Raising the carried rifle and lowering it again"> | <img src="docs/smg.gif" width="200" alt="Drawing an SMG from the chest and holstering it"> | <img src="docs/attachments.jpg" width="200" alt="Rifle with attachments on the back"> |

![Four weapons on the back](docs/lineup.jpg)

*The showcase pictures and GIFs are taken in game. The banner at the top is a render.*

## Installation

1. Download the resource and put the `shattered_sling` folder in your server's `resources` folder.
2. Make the [ox_inventory edits](#ox_inventory-edits) below.
3. Add this line to your `server.cfg`, after `ox_inventory`:
   ```cfg
   ensure shattered_sling
   ```
   Skip this if the folder it is in is already started, for example with `ensure [standalone]`.
4. Make sure weapon animations are not turned off in ox_inventory. They are on by default:
   ```cfg
   setr inventory:weaponanims true
   ```
5. Restart your server.

Made for Qbox and ox_inventory **2.48.1**. Remove any other script that shows weapons on the back, otherwise they show twice.

## ox_inventory edits

There are four edits in two files. Without them the weapons still show on the body, but ox_inventory plays its own animations. If `shattered_sling` is stopped, ox_inventory works as normal with the edits in place.

> Updating ox_inventory overwrites these edits, so make them again after every update. Search for the code instead of going by line numbers, since those change between versions.

### 1. Connect the sling

**File:** `ox_inventory/modules/weapon/client.lua`

Find this line near the top:

```lua
anims[`GROUP_STUNGUN`] = anims[`GROUP_PISTOL`]
```

Add this below it:

```lua
local function useSling(method, ...)
	if GetResourceState('shattered_sling') ~= 'started' then return end

	return exports.shattered_sling[method](nil, ...)
end

function Weapon.Switch(from, to)
	return useSling('switch', from, to)
end
```

### 2. Draw animation

**File:** `ox_inventory/modules/weapon/client.lua`

In `Weapon.Equip`, find this line:

```lua
		local anim = data.anim or anims[GetWeapontypeGroup(data.hash)]
```

Add this above it:

```lua
		sleep = useSling('draw', item.slot)

		if sleep then goto skipAnim end
```

### 3. Holster animation

**File:** `ox_inventory/modules/weapon/client.lua`

In `Weapon.Disarm`, find this line:

```lua
			ClearPedSecondaryTask(cache.ped)
```

Add this above it:

```lua
			if useSling('holster') then goto skipAnim end
```

### 4. Switch between weapons

**File:** `ox_inventory/client.lua`

In `useSlot`, find these lines:

```lua
				local weaponSlot = currentWeapon.slot
				currentWeapon = Weapon.Disarm(currentWeapon)
```

Replace them with:

```lua
				local weaponSlot = currentWeapon.slot
				currentWeapon = Weapon.Disarm(currentWeapon, weaponSlot ~= data.slot and Weapon.Switch(weaponSlot, data.slot))
```

Restart the server when all four are done.

### Check that it works

| What you do | What should happen |
| --- | --- |
| Have one rifle in your inventory | It hangs on your back |
| Use the rifle's hotkey | You draw it from your back |
| Use the hotkey again | You put it back |
| Have two rifles | One is in your left hand, the other on your back |
| Hold one rifle and use the other one's hotkey | You switch directly, without holstering first |

| Problem | Likely cause |
| --- | --- |
| The weapon shows on the body, but the old ox_inventory animation plays | Edit 2 (drawing) or edit 3 (holstering) is missing |
| The weapon shows on the body, but no animation plays | `inventory:weaponanims` is off |
| No weapon shows on the body | `shattered_sling` is not started, or the weapon is not in `shared/weapons.lua` |
| Switching between two rifles holsters the first one before drawing | Edit 4 is missing |
| `attempt to call a nil value (field 'Switch')` in F8 | Edit 4 is there, but edit 1 is missing |
| `attempt to call a nil value (global 'useSling')` in F8 | Edit 1 is missing or is placed below `Weapon.Equip` |

## Configuration

Settings are split between the files in `shared/`:

| File | What it does |
| --- | --- |
| `sling.lua` | Straps, left-hand carry, distances and clothing sizes |
| `weapons.lua` | The weapons that are shown, where they sit and their attachments |
| `pullouts.lua` | Animations and their timing |

The main options in `shared/sling.lua` are:

| Option | What it does |
| --- | --- |
| `carry` | Carry the second rifle in the left hand. Set to `false` to only show the one on the back |
| `oneHanded` | Weapon groups that can be used while the rifle stays in the left hand. Other weapons hide it |
| `tuck` | Where the rifle sits under the arm while a pistol is reloaded, and how many seconds it takes to get there. Remove it to turn this off |
| `walk.aim` | Preferred direction of the barrel when the rifle is held without the carry pose, for male (`m`) and female (`f`) peds. A higher last number points it further up |
| `distance` | How far away other players' weapons are shown, in meters |
| `fade` | How fast the strap fades in and out, in milliseconds |
| `clothes` | How far out the strap sits for each piece of clothing |

### Weapons

Each weapon in `shared/weapons.lua` has these options:

| Option | What it does |
| --- | --- |
| `side` | `back` or `front` (chest) |
| `offset` | Position on the sling |
| `hand` | Position in the right hand while drawing on the move |
| `left` | Position in the left hand while drawing and holstering |
| `carry` | Position in the left hand while carried |
| `model` | Optional model to show instead of the weapon's own |
| `parts` | Attachments that are always shown, such as the default magazine |
| `components` | Attachments that can be shown, and the bone each one sits on |

`hand`, `left` and `carry` are only used by weapons on the back. In `offset`, `left` and `carry`, the first number moves the weapon forward along the barrel and the last number moves it up. Values are in meters, so change them by about `0.01` at a time.

To stop showing a weapon, remove it from the file. It then uses ox_inventory's own animations.

## Exports

This export is available on the client:

```lua
exports.shattered_sling:setHidden(true)
exports.shattered_sling:setHidden(false)
```

It hides or shows the player's slung weapons for everyone, for example in a cutscene or a clothing store. If the resource that hid them stops, they are shown again.

The `draw`, `holster` and `switch` exports are used by the ox_inventory edits and are not meant to be called from other resources.

## Support

Need help? Join our [Discord](https://discord.gg/KfXAmc3qmh).

## License

Copyright (C) 2026 [Shattered](https://www.shattered.se/). Released under the [GNU General Public License v3.0](LICENSE).

You can use, change and share it. If you share it or a changed version, it must stay under the same license with the source code included and the credits kept.
