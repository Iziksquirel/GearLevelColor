using AddOnsMenuEntry;
using ChaosGate;

namespace GearLevelColor;

public sealed class Config
{
    public bool On { get; set; } = true;
}

// Turns the name of a piece of gear red when its level is more than 5 above the player's.
//
// The game keeps a text colour (R, G, B) next to every item name it is about to draw. At nine places, around where that
// colour is set, one instruction is replaced by a jump to a small block of code that lowers green and blue when
//     item level - player level >= 6
// and then does what the replaced instruction did. Nothing else is read or changed: no item, no stat, nothing sent.
// Player level: 16-bit at state+0x1CC, valid when byte state+0x190 is 1 (the game's own gear stat code reads the same).
public sealed class Plugin : IChaosPlugin
{
    private sealed record Site(string Name, string Id, string Signature, int Offset, int Length, int Entry, int ExitField, bool Call = false, int Skip = 0);

    private static readonly Site[] Sites =
    {
        new("item list", "gearlevel.list", "44 88 AD F4 01 00 00 44 88 AD F5 01 00 00 44 88 AD F6 01 00 00 40 88 BD F7 01 00 00 48 8B 95 80 03 00 00 0F B6 82 99 00 00 00 41 80 FD 80 0F 85", 35, 7, 1344, 1408),
        new("shop and storage", "gearlevel.shop", "44 88 B5 CC 02 00 00 44 88 B5 CD 02 00 00 44 88 B5 CE 02 00 00 8B 85 78 03 00 00 88 85 CF 02 00 00 49 8B 55 08 4D 8B 45 10 48 8D 8D 60 02 00 00 E8 ?? ?? ?? ??", 41, 7, 1424, 1486),
        new("offered items", "gearlevel.offer", "4C 89 7D E8 F3 45 0F 59 E8 41 0F 28 C5 F3 41 0F 58 C1 F3 0F 11 85 C0 00 00 00 48 8B 85 58 02 00 00 0F B6 80 B0 1A 00 00 88 85 CF 00 00 00", 40, 6, 1504, 1569),
        new("item details", "gearlevel.detail", "0F 57 DB F3 0F 2A DE 0F 10 45 58 0F 11 44 24 28 C7 44 24 38 80 80 80 00 C7 44 24 20 00 00 B4 42 48 8B 8D 48 04 00 00 4C 89 EA 45 89 E0 E8 ?? ?? ?? ??", 45, 5, 1584, 1624, Call: true),
        new("equipped item in details", "gearlevel.worn", "0F 57 DB F3 0F 2A DE 0F 10 85 28 01 00 00 0F 11 44 24 28 C7 44 24 38 80 80 80 00 C7 44 24 20 00 00 1C 43 48 8B 8D 48 04 00 00 4C 89 EA 45 89 E0 E8 ?? ?? ?? ??", 35, 7, 1632, 1678),
        new("available gear", "gearlevel.avail", "4C 8B 7D 78 48 89 44 24 30 4C 89 7C 24 28 F3 44 0F 11 64 24 20 C7 44 24 38 80 80 80 00 48 8B 8D D8 05 00 00 48 8B 95 E0 05 00 00 44 8B 85 F4 05 00 00 0F 28 DE", 9, 5, 1696, 1761, Skip: 15),
        new("equipped gear", "gearlevel.slot", "F3 41 0F 6F 44 24 08 F3 0F 16 CE F3 0F 7F 44 24 28 F3 0F 11 4C 24 20 C7 44 24 38 80 80 80 00 48 8B 8D D8 05 00 00 48 8B 95 E0 05 00 00 44 8B 85 F4 05 00 00", 0, 5, 1776, 1854, Skip: 26),
        new("status page", "gearlevel.status", "41 0F 10 44 3D 08 0F 11 44 24 28 F3 44 0F 11 54 24 20 C7 44 24 38 80 80 80 00 48 8B 8D D8 05 00 00 48 8B 95 E0 05 00 00 44 8B 85 F4 05 00 00 0F 28 DE", 0, 5, 1872, 1957, Skip: 21),
        new("trade window", "gearlevel.trade", "F3 41 0F 59 C6 F3 41 0F 58 C2 F3 0F 11 85 18 02 00 00 8B 85 58 02 00 00 88 85 27 02 00 00 B9 00 00 00 3F 31 D2 45 31 C0 E8 ?? ?? ?? ?? 89 C6 89 C1 BA 00 00 00 44 45 31 C0", 30, 5, 1968, 2233),
    };

    // The game's own read of the player level. If this is gone, the layout has changed and nothing is patched.
    private const string LevelRead = "0F BF 81 CC 01 00 00 F6 81 90 01 00 00 01 41 BC 01 00 00 00 44 0F 45 E0 0F 57 F6 BF";

    // Custom HUD draws the item menus itself and reads this: gear more than this many levels above the player gets a red name there. Null = off.
    private const string HudKey = "ChaosGate.RedGearAbove";
    private const int Above = 5;

    private PluginContext _ctx = null!;
    private readonly List<CodePatch> _patches = new();
    private bool _done;
    private double _next;
    private int _tries;
    private AddOnsEntry? _entry;
    private string _status = "Starting...";
    private Config _config = new();

    public bool HasSettings => true;

    public void Initialize(PluginContext context)
    {
        _ctx = context;
        _config = _ctx.LoadConfig<Config>() ?? new Config();
        _entry = new AddOnsEntry("GearLevelColor", "Gear Level Color", () => [$"Red names\t{AddOnsEntry.OnOff(_config.On)}\tFor gear more than 5 levels above you."], (_, _) => Switch());
        _ctx.Update += OnUpdate;
        Share();
    }

    public void Dispose()
    {
        _entry?.Dispose();
        _ctx.Update -= OnUpdate;
        AppDomain.CurrentDomain.SetData(HudKey, null);
        Release();
    }

    // Does not wait for the patches: Custom HUD finds the levels itself, also in a game version that this plugin does not know.
    private void Share() => AppDomain.CurrentDomain.SetData(HudKey, _config.On ? Above : null);

    private void Release()
    {
        foreach (var p in _patches) p.Dispose();
        _patches.Clear();
    }

    private void Switch()
    {
        _config.On = !_config.On;
        _ctx.SaveConfig(_config);
        Share();
        _done = false;
        _tries = 0;
        _next = 0;
        if (_config.On) return;
        Release();
        _status = "Off.";
    }

    private void OnUpdate()
    {
        if (!_config.On || _done || _ctx.Game.Time < _next) return;
        _next = _ctx.Game.Time + 5;
        if (!_ctx.Memory.Available) { _status = "Waiting for the game..."; return; }
        _done = Apply() || ++_tries >= 3;
        _ctx.Log.Info(_status);
        if (_done && _patches.Count == 0) _ctx.Notify("Gear Level Color", _status, NotifyKind.Error);
    }

    private bool Apply()
    {
        var mem = _ctx.Memory;
        if (mem.Resolve("gearlevel.level", LevelRead) == 0)
        {
            _status = "This game version is different, so the game's own menus stay as they are. The addon needs an update.";
            return false;
        }

        // Every place must be found and look as expected before anything is changed.
        var at = new nint[Sites.Length];
        var old = new byte[Sites.Length][];
        for (var i = 0; i < Sites.Length; i++)
        {
            var s = Sites[i];
            var match = mem.Resolve(s.Id, s.Signature);
            old[i] = new byte[s.Length];
            if (match == 0 || mem.ReadBytes(match + s.Offset, old[i]) != s.Length || (s.Call && old[i][0] != 0xE8))
            {
                _status = $"This game version is different ({s.Name} not found), so the game's own menus stay as they are. The addon needs an update.";
                return false;
            }
            at[i] = match + s.Offset;
        }

        var cave = mem.WriteCodeCave("red-names", Data.TableSize + Data.Code.Length / 2, address => Build(address, at, old));
        if (cave == 0) { _status = "No room for the colour code. The game is unchanged."; return false; }

        for (var i = 0; i < Sites.Length; i++)
        {
            var s = Sites[i];
            var jump = new byte[s.Length];
            Array.Fill(jump, (byte)0x90);
            if (s.Length == 7) jump[5] = 0x66;                     // one two-byte nop
            jump[0] = (byte)(s.Call ? 0xE8 : 0xE9);
            PutRel32(jump, 1, at[i] + 1, cave + s.Entry);
            var patch = mem.PatchCode(at[i], old[i], jump);
            if (patch == null)
            {
                Release();
                _status = $"Could not change the {s.Name}. The game is unchanged.";
                return false;
            }
            _patches.Add(patch);
        }
        _status = "On: gear more than 5 levels above you has a red name.";
        return true;
    }

    private static byte[] Build(nint cave, nint[] at, byte[][] old)
    {
        var code = new byte[Data.TableSize + Data.Code.Length / 2];
        for (var c = 0; c < Data.Levels.Length; c++)
            for (var i = 0; i < Data.Levels[c].Length / 2; i++)
                code[c * 128 + i] = byte.Parse(Data.Levels[c].AsSpan(i * 2, 2));
        Convert.FromHexString(Data.Code).CopyTo(code, Data.TableSize);
        for (var i = 0; i < Sites.Length; i++)
        {
            // Back to the next instruction that the cave has not run itself, or on to the function the replaced call went to.
            var exit = at[i] + Sites[i].Length + Sites[i].Skip;
            if (Sites[i].Call) exit += BitConverter.ToInt32(old[i], 1);
            PutRel32(code, Sites[i].ExitField, cave + Sites[i].ExitField, exit);
        }
        return code;
    }

    private static void PutRel32(byte[] code, int index, nint fieldAddress, nint target)
        => BitConverter.TryWriteBytes(code.AsSpan(index, 4), checked((int)(target - (fieldAddress + 4))));

    public void Draw() { }

    public void DrawSettings()
    {
        Ui.TextWrapped(_status);
        var on = _config.On;
        if (Ui.Checkbox("Red names", ref on)) Switch();
        Ui.TextWrapped("Works in your item list, equipment page, shops, storage, trades and the item details. Turn the plugin off to get the normal colours back.");
    }
}
