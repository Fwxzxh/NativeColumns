# User guide

[NativeColumns](../README.md) · [Live settings and shortcuts](automation.md#live-settings-and-shortcuts) · [Navigation performance](motion.md#navigation-performance)

## Default shortcuts

1. Open `~/Applications/NativeColumns.app`.
2. In System Settings → Privacy & Security, grant NativeColumns Accessibility access.
3. If macOS asks you to restart the app, open it again.
4. With two or more standard windows on the same desktop, try these shortcuts.

| Shortcut | Action |
|---|---|
| ⌃ ⌥ , | Show or hide the settings panel |
| ⌃ ⌥ Space | Open the window navigator |
| ⌃ ⌥ S | Show or hide the scratchpad group |
| ⌃ ⌥ ⇧ S | Add or release the focused application |
| ⌃ ⌥ N | Focus the next scratchpad app |
| ⌃ ⌥ R | Arrange the floating group |
| ⌥ ⇧ L | Switch the current desktop between tiled and floating modes |
| ⌥ ⇧ Space | Detach the active window or return it to the columns |
| ⌥ T | Enable or recalculate the columns on this desktop |
| ⌥ ← / → | Focus the column to the left or right |
| ⌥ ⇧ ← / → | Move the window into the adjacent column or split it into a new column |
| ⌃ ⌥ ⇧ ← / → | Swap entire columns and keep their rows intact |
| ⌥ [ / ] | Stack the window in the left or right column. If already stacked, split it into a new column on that side. |
| ⌃ ⌥ T | Switch the active column between rows and tabs |
| ⌥ ↑ / ↓ | Focus another row or tab in the column |
| ⌥ ⇧ ↑ / ↓ | Swap rows |
| ⌥ Tab | Return to the previously focused window on this desktop |
| ⌥ Home / End | Focus the first or last column |
| ⌥ , / . | Select the previous or next width: ⅓, ½, or ⅔ |
| ⌥ − / = | Adjust the width in 5% steps |
| ⌥ ⇧ − / = | Adjust the height in 5% steps |
| ⌃ ⌥ R | Give all rows in the column equal heights |
| ⌥ ⇧ F | Toggle full width within the desktop |
| ⌥ ⇧ B | Balance all columns and rows on the desktop |
| ⌥ ⇧ T | Stop tiling the current desktop and restore its window positions |
| ⌃ ⌥ Q | Quit. If NativeColumns manages the active desktop, it restores that desktop first. |

NativeColumns reserves navigation and size shortcuts only on managed desktops with multiple eligible windows. These shortcuts override shortcuts that move or select text by word. When you restore the desktop, NativeColumns releases them. Shortcuts to arrange windows, restore positions, and quit are global.

### Change a shortcut

In **Atajos → NativeColumns**, click the pencil to edit or reset a command. Choose at least one modifier (`ctrl`, `alt`, `cmd`) and one physical ANSI key. You can also add `shift`.

NativeColumns accepts letters, digits, punctuation, and these keys: `left`, `right`, `up`, `down`, `space`, `tab`, `home`, `end`, `return`, `escape`, and `delete`.

This guide uses the default shortcuts. NativeColumns checks for duplicates, enabled shortcuts to send windows, system reservations, and availability for global registration. macOS cannot always detect shortcuts that other apps use internally. Mission Control shortcuts remain in macOS settings.

## Move a window

1. With Ardia on the left and Ghostty on the right, focus Ghostty.
2. Press ⌥⇧← to put Ghostty below Ardia.
3. Press ⌥⇧↑ to move Ghostty above Ardia.
4. Press ⌥⇧→ to return Ghostty to its own column on the right.

Focus stays with the window. The tabs inside each app do not change.

If minimum heights and margins prevent stacking, ⌥⇧← and ⌥⇧→ swap entire columns. In this case, the bracket shortcuts leave the layout intact. Neither action wraps to the opposite end or switches Spaces.

The shortcuts match the local OmniWM settings with `moveWindowStacksIntoColumn` enabled. They also retain the [Niri](https://github.com/niri-wm/niri/blob/main/resources/default-config.kdl#L527-L531) alternative.

## Resize tiled windows with the mouse

Drag either window’s shared edge to resize two fully visible tiles. For an alternative grip, hover over the midpoint of the gap to reveal a small handle. A horizontal divider changes just the two adjoining rows. A vertical divider changes the width of both columns, including their rows and tabs. NativeColumns keeps the outer edges and the configured gap in place and saves the proportions when you release the mouse.

The handle stops at the configured minimum size of either side. When dragging a native edge, macOS controls that window until mouse-up, when NativeColumns reconciles the final sizes. With a zero gap, use the native edges.

## Horizontal scrolling

Each Space keeps its own scroll position. When focus changes, columns keep their widths. The view scrolls only far enough to show the entire active column. Partially visible columns keep their size. A single column fills the usable area.

All columns move in the same row. This includes columns that enter or leave the view. Columns outside the usable area leave 1 to 5 pt in the margin so macOS can still detect them. When you reverse direction, the animation continues from its last position.

To try horizontal scrolling:

1. With Ghostty on the left and Ardia on the right, focus Ardia.
2. Press ⌥⇧F to give Ardia the full width.
3. Press ⌥← to return to Ghostty. The left half of Ardia remains visible on the right.
4. Press ⌥→ to return to Ardia.
5. Press ⌥⇧F again to restore the previous width, or ⌥⇧B to balance all columns.

## Detach a window

1. On a tiled desktop, focus a window.
2. Press **⌥⇧Space** to detach it.
3. Move or resize the floating window.
4. Press **⌥⇧Space** again to return it to its column.

You can also use **General → Ventana en foco**. The next time you detach the window, it returns to its last floating position and size.

NativeColumns uses a per-window cache to try to restore the row next to its original neighbors. It keeps changes to other columns. If you closed the other windows in the stack, NativeColumns looks for adjacent columns. The available space and each app’s minimum size determine the final size.

## Column tabs · Experimental

1. With two windows in adjacent columns, focus the window on the right.
2. If both windows fit, press **⌥⇧←** to stack them.
3. Press **⌃⌥T** to switch that column between rows (Fit) and tabs.

The NativeColumns menu also offers **Mostrar como pestañas** and **Volver a filas**. Other columns keep their layouts.

- To switch windows, click a tab or press **⌥↑ / ⌥↓**.
- To reorder tabs, press **⌥⇧↑ / ⌥⇧↓**.
- To switch columns, press **⌥← / ⌥→**. When you return, NativeColumns selects the last active tab.
- To restore the Fit row proportions, press **⌃⌥T**. You can adjust individual heights only in Fit.
- To restore the windows on the desktop, press **⌥⇧T** as usual.

The menu bar shows a tabbed column as one window with a strip at the top. The most prominent mark identifies the selected tab even after focus moves to another column. With many tabs, the mark moves along a continuous line. The thumbnail footer shows the position of the focused tab or the tab under the pointer.

To see the position of the focused tab, hover over the indicator. To focus a tab, open the menu. Then click the tab icon in the thumbnail.

The tab bar occupies 40 pt above the column and appears for two or more windows. If any window needs more than the remaining height, NativeColumns does not enable tabs. NativeColumns saves the selection and mode with the layout as long as the windows keep their identities.

All windows share the same position and size. The selected window comes to the front. The others stay open behind it. A translucent app can reveal the window underneath. Mission Control can show each window separately.

The tab bar disappears during horizontal scrolling. This version does not support preset heights or continuous vertical scrolling.

## Global scratchpad (experimental)

Focus a standard window and press **⌃⌥⇧S** to share its running application across
normal desktops. The operation affects **all windows of that process**. Keep its
windows on one desktop before adding it. To return the application to the current
desktop, focus it and press **⌃⌥⇧S** again.

**⌃⌥S** shows or hides the group. **⌃⌥N** switches focus within it.
When the scratchpad has focus and contains two or more apps, the desktop navigation bindings
apply to its apps, including your customized shortcuts. **⌥←/→/↑/↓** follows
window positions, **⌥Tab** returns to the previous app, and **⌥Home/End** jumps
to the first or last app in the bar. **⌥⇧←/→** reorders the bar. **⌃⌥⇧←/→**
and **⌥⇧↑/↓** swap neighbors in the indicated direction. The scratchpad has no
column groups. With a single app, navigation keys remain available for editing.
The floating bar at the top lets you click to focus, drag to reorder, or right-click
to return an app to the current desktop. Use + to add an app visible on this desktop
and … to arrange or hide the group. When auto-hide is enabled, the bar
tucks away after three seconds. Move the pointer to the top center to reveal it again.
The pin keeps the group open when you switch apps. The × button hides it.
By default, changing focus to another regular app hides the group without ending the sessions.
While the scratchpad is open, the menu bar replaces the diagram with a stack icon.
An outline indicates an empty scratchpad and a filled stack indicates apps are present.
With apps present, a translucent shade behind the windows lets clicks through. The group slides up
by at most 22 points as the shade fades in. Toggle again to reverse the motion.
The transition follows the configured speed and skips animation with Reduce
Motion or the Instant style.

Adding a member or pressing **⌃⌥R** places windows side by side with an
18-point gap. If needed, resizable windows share the reduction in width
according to how much room each has above its minimum. Windows wrap into rows
when their minimum widths cannot fit together. Fixed-size windows keep their
size. Overlap is still possible if the minimum sizes exceed the available area.

You can move and resize windows freely. Reopening preserves their arrangement
unless one window covers at least 65% of the smaller window, in which case
the scratchpad arranges the group again. When windows are stacked at the same
horizontal center, **⌥←/→** follows the order in the toolbar.

Membership survives a manager restart and ends when the app quits. If the
scratchpad is empty, **⌃⌥S** opens a dimmed desktop with the toolbar and
**Añadir aplicación**. Press Return or click **+** to open the centered app picker.
Type to filter, use ↑ and ↓ to select, and press Return to add an app.
Escape or a click outside returns to the scratchpad. Press Escape again to close
the empty desktop. Ghostty starts only if you choose **Nueva terminal de Ghostty**
from **+**. The empty toolbar stays visible.

In **Ajustes → Scratchpad**, adjust the background dimming, pin the desktop,
change toolbar auto-hide, and choose favorite apps. Favorites persist across
launches and appear in **+**. Choosing one opens it or uses its existing window
on this desktop. Adding an app still affects the entire process.

The menu bar panel shows the scratchpad and its app icons. Click the row to
toggle it. Drop a window on the row or use its context menu to add its app.

The installed CLI accepts `scratchpad show|hide|toggle|assign|next|arrange|status`.
Use `scratchpad add ID` to include a standard window by its WindowServer ID.
Launch and hiding are asynchronous. Use `scratchpad status` to check the result. An empty scratchpad reports `empty_open` while visible and `empty` when closed.
Space assignment uses optional private SkyLight functions and checks the resulting
window membership. Full-screen Spaces are outside the supported desktop list.

## Window navigator and Computer Use

Press **⌃⌥Space** or select **Navegador de ventanas** in the menu bar. From the CLI, use `navigator show` or `navigator hide`.

The panel shows a snapshot. If the layout changes, click **Actualizar**.

- To search all desktops, type an app name or part of its bundle identifier. The search excludes document and page titles.
- With an empty search field, use ← and → to browse desktops. You can also use ⌘1…⌘9 and ⌘0 for desktops 1 through 10.
- To visit the selected desktop, even an empty one, click **Ir al escritorio**. The bottom mark indicates the current desktop.
- To select a window, use ↑ and ↓ or Tab and ⇧Tab.
- To focus the window, press Return or click it.
- To close the panel, press Esc.

Desktop switches require the corresponding Mission Control shortcuts. Accessibility exposes these identifiers:

- `nativecolumns.search`
- `nativecolumns.space.N`
- `nativecolumns.column.C` (0 for windows without a column)
- `nativecolumns.window.N.ID`
- `nativecolumns.visit`
- `nativecolumns.results.N` for groups in search results
- `nativecolumns.tab.ID` for tabs in desktop tab bars

Use `AXPress` for buttons. Desktop numbers and identifiers can change after you reorder desktops or reopen windows.

## Desktops and margins

In **Escritorios**, select a mode for each Space. NativeColumns remembers the mode by desktop ID. Changes to the desktop number in Mission Control do not affect the mode. New desktops start in floating mode. Changes to other desktops take effect on your next visit.

When you return to a tiled desktop, macOS can leave focus empty or on a window that no longer exists. This can happen after you close a floating video. In either case, NativeColumns tries to restore focus to the last focused managed window. During the first second, it checks that the window remains visible on that desktop and belongs to the same process. If another window retains focus or you click on your return, NativeColumns respects your choice.

When you switch to floating mode, NativeColumns saves the columns, stacks, sizes, focus, and scroll position. When you return to tiled mode, it restores windows still open on that desktop and adds new windows at the end. In tiled mode, it also saves a copy after 0.8 seconds of inactivity. NativeColumns stores the cache in `frames.json` and does not reopen apps. It remembers individual exceptions for each window.

In **Márgenes**, set each edge margin and the gap between windows from 0 to 80 pt. All five values default to 12 pt and apply to all tiled desktops. When the menu bar is visible, the top margin starts at its bottom edge.

- Drag a control to preview the change in the thumbnail.
- Release the control to save the change and apply it to the desktop.
- Use the arrow keys to adjust the value by 1 pt at a time.
- Select **Vincular bordes** to apply the next edge adjustment to all four edges. The gap between windows stays independent.
- Select **Restablecer a 12 pt** to reset all five values.

## Send a window to another desktop

Focus a standard window. Press **⌃⌥⇧H** to send it to the previous desktop or **⌃⌥⇧L** to send it to the next one.

NativeColumns requests the move and checks the destination. macOS controls desktop switches. The first and last desktops do not wrap around to each other.

Open the settings panel (⌃⌥,). Then select **Atajos**.

- **NativeColumns** groups shortcuts by function and marks combinations already in use.
- **Enviar ventana** lets you click a destination or enable its shortcut. By default, ⌥⇧⌘1–0 for desktops 1–10 are off. Both shortcuts for adjacent desktops are on. Each switch works independently.
- **macOS** shows the detected Mission Control navigation shortcuts in a read-only list. The refresh button checks reservations again. If a shortcut is in use, click the destination button.

Destinations follow the current Mission Control order of standard desktops on the monitor. The destination mode takes effect on your next visit. NativeColumns needs Accessibility access to send windows.

On macOS 27, NativeColumns opens Mission Control and drags the thumbnail with the pointer. It waits for macOS to report that the window reached its destination. Full-screen Spaces or an unidentified destination can cause the move to stop. Earlier versions of macOS use SkyLight for the move.

On macOS 27, leave the mouse and keyboard idle for a few seconds during the move. If the move fails, review **Atajos → Enviar ventana**. Then check the window location in Mission Control.

## Control center

| Menu bar action | Result |
|---|---|
| Click | Open or close the control center |
| Right-click or ⌃ + click | Open settings (**Configuración**) |
| ⌥ + click | Switch the current desktop between tiled and floating modes |

The optional desktop number appears before the diagram. With the number visible, the status item reserves 78 pt in adaptive mode and 54 pt in compact mode.

In tiled mode, the **Adaptable** layout uses 24 to 46 pt based on column proportions and usable screen area. It shows up to eight columns and three rows per column around the focused window. The filled cell marks that window. When part of the layout extends offscreen, the bottom line marks the visible section. The panel is 402 pt wide. Its thumbnail uses the same reference and supports scrolling through the entire layout.

As the old thumbnail leaves, the new one enters from the right for forward moves or the left for backward moves. At normal speed, the native style starts fast and slows gradually over 380 ms. The number rolls in place, up for forward moves and down for backward moves. The transition skips intermediate desktops.

The indicator fades during mode changes or column rearrangements. When you switch windows, the fill moves and resizes to match the new cell. When you switch tabs, the top mark moves. If focus changes again during the transition, motion continues from the visible position. The bottom bar tracks window scrolling.

Transitions use the selected speed. **Instantáneo** and macOS Reduce Motion (**Reducir movimiento**) disable transitions.

The menu bar reserves a fixed width for each combination of size and visible number. With keyboard access, it recognizes unique numbered Mission Control shortcuts by key code and modifiers. It does not read text or save keystrokes.

The menu bar prepares the destination outside the visible thumbnail area. It waits for the desktop change notification before it starts to slow the animation. It allows a 140 ms margin from the expected arrival time for the menu bar update. The slide starts when the main thread can draw and the status window is visible. It waits up to 500 ms for visibility after the scheduled start. If the notification does not arrive, a timeout limits the wait. The menu bar checks the actual desktop to correct prediction errors. If macOS reports a switch before shortcut prediction runs, or the switch comes from a gesture, the indicator animates as soon as the destination is known.

In **General → Barra de menús**, select **Compacta** to restore the 22 pt icon with up to three columns. You can also hide the desktop number.

In floating mode, the thumbnail shows the positions and overlap of up to five desktop windows (three in **Compacta**). The focused window appears filled. A dotted frame means that no visible windows belong to this desktop. A warning triangle indicates that NativeColumns lacks Accessibility access.

In **General → Barra de menús → Laboratorio de movimiento**, you can compare two temporary indicators. A shows the full 300 ms slide. B shows only the final slowdown. You can adjust the duration and slowdown for B. Changes appear on the next transition. The lab uses simulated desktops and discards the settings on close.

To identify the indicators, hover over them.

The control center uses layout geometry and app icons. It does not capture images of window content. Compatible floating windows appear in a list.

- Select a desktop number to visit it using its Mission Control shortcut. The panel stays open and updates the window map when you change desktops using a number, a shortcut, or a swipe. Dots mark desktops with known windows. Inactive desktop information reflects the last visit.
- Click a thumbnail or floating window to focus it. Hover for the window title.
- Drag a tile onto another tile to exchange just those windows. Drag a window onto another desktop number to send it there. On macOS 27, let Mission Control finish before using the pointer.
- Right-click a window to move it, group it with another column, split it out, or switch between tabs and rows. The available actions depend on the window and its column.
- **Buscar ventana** opens the window navigator. **Ajustes** opens preferences. The ellipsis menu includes **Salir de NativeColumns**.
- For layouts with many rows or columns, scroll through the thumbnail.
- Use the mode button to switch desktop modes.
- Use quick actions to detach or return the focused window, toggle full width, or balance the layout.
- To close the panel, you can also click outside it.

## Window animation

When you close the focused window, macOS can leave focus empty. In that case, NativeColumns looks for the last available window on that desktop. If another window already has focus, NativeColumns keeps that selection.

On an organized desktop, NativeColumns places a new focused window immediately to the right of the active column. Other windows move and resize. In **Nativo** at 1×, a short adjustment takes about 190 ms. Longer moves take more time. An app can show its initial position before Accessibility permits the move.

**Instantáneo** and Reduce Motion disable the transition. NativeColumns adjusts windows that need a resize outside the usable area directly, without a transition.

**Desplazamiento** offers four styles:

- **Nativo** uses the default Core Animation curve.
- **Spring** uses a damped spring without bounce.
- **Suave** keeps the previous symmetric curve.
- **Instantáneo** skips the animation.

If you previously disabled animations, NativeColumns keeps that choice. macOS Reduce Motion takes precedence for both columns and the focus border.

Speed ranges from 0.5× to 1.5×. At 1×, a 1274 pt move takes 250 ms in **Nativo** or **Spring** and 300 ms in **Suave**. Shorter moves take less time. Longer moves take up to 20% more time.

When you interrupt a scroll, the spring continues from the current row position and velocity. It limits the distance the row travels as it slows. The animation moves windows only horizontally and only at a constant size. macOS controls trackpad gestures and desktop switches.

### Possible delay during column moves

When you open the control center, a notice lists apps in columns with the `AXEnhancedUserInterface` Accessibility property enabled. macOS can add a second animation to these apps. This can make windows appear to separate during a move. Even with normal motion, the notice indicates a potential delay.

During animated scrolling, NativeColumns tries to suspend the property once per app. It tries to restore the property at the end of the animation or on cancellation. If VoiceOver is active at the start of the move, NativeColumns leaves the property unchanged. Other accessibility tools can experience a brief interruption. Opening the panel does not change the property.

To prevent NativeColumns from changing the property, select **Instantáneo** under **Desplazamiento**.

## Focus and permissions

The panel shows the name and title of the focused window. NativeColumns does not save them in the backup. It does not require Screen Recording or Input Monitoring access. After a locally signed update, macOS can request Accessibility access again.

To see the name and title, use **Ajustes** to enable Accessibility:

1. In **Permisos**, click **Abrir Ajustes…**.
2. Drag the NativeColumns icon from **Accesibilidad** to the app list.
3. Turn on the switch.
4. Approve the macOS prompt.

The icon shares the bundle URL of the running app. **Verificar de nuevo** checks access and updates focus. The timestamp shows the latest manual check, panel opening, or detected permission change.

The focus border requires Accessibility access. On tiled windows it appears when at least two windows share the tiled layout. Stacked rows count. Standard floating windows, including those detached from a tiled layout, use the same live drag tracking as the scratchpad. The border disappears during scrolling, on unsupported desktops, in full screen, and on windows in other layers. You can disable the border or choose from five colors and thicknesses from 1 to 5 pt.

You can close the panel without quitting the app. To reopen it, right-click the menu bar icon, press ⌃ ⌥ , or reopen NativeColumns in Finder.

### Focus animation

In **Apariencia → Ventana en foco**, disable **Animar al cambiar el foco** to keep the border static. This does not change column animation.

In **Nativo** at 1×, the border starts thin and slightly brighter. It returns to the selected color and thickness in 180 ms. If focus changes again within 160 ms, only the opacity changes over 75 ms. **Instantáneo** and Reduce Motion disable the effect.

When switching desktops, the outline keeps its final color and thickness. At 1×, a recognized desktop shortcut fades out the old outline over 90 ms. Once the destination layout is ready, the new outline fades in over 160 ms.

### Adjust the border

In **Apariencia → Ventana en foco**, the automatic radius follows the four corners that macOS reports for each window. The border keeps the selected thickness and color. The default curvature is continuous. The initial gap is 0 pt.

- Select **Manual** to set a global radius from 0 to 48 pt. A radius of 0 gives square corners.
- Select **Circular** for simple arcs. Curvature and radius are independent.
- Set the gap between the window and the border from 0 to 8 pt.

If the available space is less than the gap plus the thickness, the screen clips the outer border. To see the full border, increase the margin on that side.

Corner detection uses optional private SkyLight queries. If the queries fail, NativeColumns uses a radius of 16 pt on macOS 26 or later and 9 pt on earlier versions. Apps that draw their own frames can show a shape that differs from the one macOS reports.

## Window rules

1. Focus a window.
2. Open **Configuración → Reglas → Crear regla**.
3. Choose standard windows, dialogs and panels, a title fragment, or Bitwarden passkey requests in Ardia.

When you switch windows, the editor keeps the selected app. You can edit or remove a rule in the list. NativeColumns saves changes in `configuration.json` and applies them to the active desktop. Other desktops update on your next visit.

For example, to open standard windows in columns at 60% width and keep the preferences window floating:

1. Create a **Ventanas normales** rule with **Columnas** and an initial width of 60%.
2. Add an **El título contiene…** rule with the text “Preferencias” and the mode **Flotante**.

NativeColumns saves only the title fragment you enter. The comparison ignores case. If several fragments match, the longest wins. For equal lengths, the first match in the list wins.

Floating desktop mode suspends rules. In tiled mode, NativeColumns uses this order of precedence:

1. Manual detachment
2. Title rule
3. Window type rule
4. Defaults

NativeColumns does not force modal windows, fixed windows, or windows too large for the usable area into columns. The optional initial width of 5% to 95% applies to new columns. NativeColumns keeps adjusted or restored widths. A single column fills the available area.

The panel shows the classification of the focused window and the reason for it. **Columnas** means that the window supports tiling. NativeColumns arranges it only after you activate the desktop. Floating windows keep their position and size without a focus border. Ignored windows have no place in the layout and no focus border. On an active desktop, NativeColumns retries detection of pending windows up to three times.

System Settings, Calculator, Photo Booth, Simulator, iPhone Mirroring, Screen Sharing, and Remote Desktop float. NativeColumns filters out overlays and secondary windows. Title-based detection of floating video works only for known browsers and titles in Spanish or English. Without Accessibility access, the panel provides only a partial estimate.

In Ardia, NativeColumns identifies Bitwarden passkey requests by a height of 570 pt and a width of 380, 480, or 600 pt. If the title contains “Bitwarden”, equals “Ardia”, or is still empty, a window of that size floats. This heuristic can match another window of the same size. The rule does not save titles or read page content.

`Sources/Columns/Rules/AppSizeConstraints.swift` defines minimum sizes for 13 apps. For other apps, NativeColumns uses 400 × 250 pt. Each column respects the minimum sizes of its windows. As a result, only part of an adjacent column can remain visible. If a window cannot fit even on its own, it floats.

NativeColumns uses its own implementation based on the behavior and size references of [OmniWM](https://github.com/OmniNull/OmniWM/tree/6809f789b6cf1f2b65d12c9dcf09a26e11481f86/Sources/OmniWM/Core). macOS controls Spaces and full-screen mode.

## Recovery

To restore several desktops before you quit, press ⌥ ⇧ T on each one.

NativeColumns saves the positions from before the first change in `~/Library/Application Support/NativeColumns/frames.json`. It does not save window titles or content. The same windows must remain open in the same Space and process. Apps can enforce minimum sizes or reject changes to window positions and sizes.

After you reopen NativeColumns, restore any minimized windows that you want to recover. Then press ⌥ ⇧ T on each desktop that still needs recovery.

## Limits

NativeColumns supports one monitor and standard Spaces only. It uses private SkyLight symbols to read Spaces and send windows. It uses a private API to match IDs to Accessibility elements. macOS can change these interfaces.

The preview filters windows by size, layer, and desktop membership. NativeColumns also requires standard windows that can move and resize. It excludes floating panels, dialogs, minimized windows, and surfaces shared across desktops. Some apps limit movement beyond the monitor.

The cache identifies open windows by desktop, window, process, and start date. If you close and reopen an app, its identity changes.

After an unexpected shutdown, press ⌥⇧T on the affected desktop to restore original positions, even on an apparently unmanaged desktop.

NativeColumns identifies shortcuts by physical key position on a US keyboard.

If the minimum row sizes exceed the available space, NativeColumns shows only the active row in that column. Use ⌥↑ and ⌥↓ to switch rows.
