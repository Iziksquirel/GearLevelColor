# Gear Level Color

A [ChaosGate](https://github.com/dotChaosGate/ChaosGate) plugin for .hack//Epitaph. Gear more than 5 levels above your own level has a red name in your items, equipment page, shops, storage, trades and the item details.

It only changes a text colour on your own screen. The item's level is already in the game's own item description.

The red names can be turned on or off in the plugin's settings, or in the game under **AddOns** with [AddOns Menu](https://github.com/Iziksquirel/AddOnsMenu).

With [Custom HUD](https://github.com/dotChaosGate/CustomHud), which draws the item menus itself, the names are red there too from Custom HUD 0.18.6 on.

## How it works

The game sets a text colour (R, G, B) for every item name it draws. At nine places around that, one instruction is replaced with `GameMemory.PatchCode` by a jump or call to a block written with `GameMemory.WriteCodeCave`. The block lowers green and blue when `item level - player level >= 6`, runs the replaced instruction and goes back.

- [`cave.asm`](GearLevelColor/cave.asm) is the commented source of the machine code in `Data.cs`.
- [`Data.cs`](GearLevelColor/Data.cs) also holds the level of each piece of equipment, by category and item number, as the item descriptions in client 0.1.825a give it.
- The player's level is only read. Nothing about an item, a stat or the player is changed, nothing is sent, and nothing is automated.
- **Custom HUD:** while the red names are on, the plugin shares the number 5 as `ChaosGate.RedGearAbove` with `AppDomain.CurrentDomain.SetData`. Custom HUD reads it and colours the names itself.
- Turning the plugin off restores the nine instructions. No game files are changed.
- Made for client 0.1.825a as updated on December 31, 2026. All places are found by signature before anything is changed. If one is missing after a game update, the plugin leaves the game as it is and says so in its settings.

Equipment added by a later game update is not coloured until the level table is updated.

## Build

With the .NET 8 SDK, against a ChaosGate checkout or an install:

```
dotnet build GearLevelColor -c Release -p:ChaosGateRepo=<full path to a ChaosGate checkout>
dotnet build GearLevelColor -c Release -p:ChaosGateFramework=<ChaosGate install>\framework
```

## License

[MIT](LICENSE)
