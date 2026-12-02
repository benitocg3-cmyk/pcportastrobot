using System;
using System.Collections.Generic;

namespace AstroHybrid.App.Services
{
    // Keep existing indices stable: settings written by older launchers use 0..4.
    public static class ControllerProfiles
    {
        public const int SteamControllerIndex = 5;

        public static string[] Labels => new[]
        {
            "Auto - the controller you press (recommended)",
            "PlayStation (DualSense, DualShock 4)",
            "Xbox",
            "Switch Pro (and compatible pads)",
            "Other / generic",
            "Steam Controller (2026)",
        };

        public static string[] Values => new[] { "auto", "ps", "xbox", "switch", "generic", "steam" };

        public static string ValueForIndex(int index)
        {
            var values = Values;
            return index >= 0 && index < values.Length ? values[index] : "auto";
        }

        public static Dictionary<string, string> RuntimeEnvironment(string preference, bool motion)
        {
            return new Dictionary<string, string>
            {
                ["ASTROHYBRID_PAD_PREFER"] = Array.IndexOf(Values, preference) >= 0 ? preference : "auto",
                ["ASTROHYBRID_PAD_MOTION"] = motion ? "1" : "0",
            };
        }

        public static bool IsSteamController(string name, string pnpId, ushort vendor = 0, ushort product = 0)
        {
            // SDL's pinned controller_list.h: Triton USB/BLE, Proteus and Nereid receivers.
            // Valve also makes headsets, the Deck and virtual Xbox pads; VID alone is insufficient.
            if (vendor == 0x28DE && product >= 0x1302 && product <= 0x1305)
                return true;

            var pnp = pnpId.ToLowerInvariant();
            if ((pnp.Contains("vid_28de") || pnp.Contains("vendor=28de")) &&
                (pnp.Contains("pid_1302") || pnp.Contains("pid_1303") ||
                 pnp.Contains("pid_1304") || pnp.Contains("pid_1305") ||
                 pnp.Contains("product=1302") || pnp.Contains("product=1303") ||
                 pnp.Contains("product=1304") || pnp.Contains("product=1305")))
                return true;

            // Name fallback for drivers that omit USB IDs, without claiming every Steam device.
            return name.IndexOf("Steam Controller (2026)", StringComparison.OrdinalIgnoreCase) >= 0 ||
                   name.IndexOf("Steam Triton", StringComparison.OrdinalIgnoreCase) >= 0;
        }

        public const string SteamControllerNote =
            "Native mode (USB, Puck or Bluetooth): both sticks, gyro/accelerometer, rumble and both touchpads. " +
            "The left and right pads cover the left and right halves of the PS5 touchpad. " +
            "R4 = A/Cross, L4 = X/Square, R5 = B/Circle, L5 = View/Back (right-stick tilt when gyro is off). " +
            "Custom pad bindings take priority. Exit Steam completely for native mode: its Desktop Layout " +
            "can send duplicate keyboard/mouse input while the game reads the controller. " +
            "Restart the game after changing vibration strength. Puck output settings are restored on normal exit. " +
            "Steam Input alternative: add AstroHybrid as a non-Steam game and use the Gamepad template. " +
            "It appears as an Xbox pad; use View/Back + right stick for tilt and configure extra inputs in Steam. " +
            "DualSense adaptive triggers, speaker and HD haptics are not provided by this profile.";
    }
}
