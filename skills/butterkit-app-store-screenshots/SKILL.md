---
name: butterkit-app-store-screenshots
description: Design, localize and publish App Store screenshots with ButterKit, a native Mac app that an agent drives through its MCP server. Use this skill whenever someone asks for App Store screenshots, store listing images, device mockups of their app, screenshots translated into other languages, or screenshots and metadata uploaded to App Store Connect, even if they never mention ButterKit. Also use it when the ButterKit tools are missing and the app or its MCP server needs to be installed or connected.
license: MIT
compatibility: macOS 26 or later. Needs the ButterKit app and an agent that supports MCP servers over stdio.
---

# App Store screenshots with ButterKit

ButterKit is a Mac app that lays out App Store screenshots: your app's real screens on 3D devices, with a headline, a background, and one artboard per screenshot. It translates the set into other languages and uploads it to App Store Connect. Everything runs on the user's Mac.

An agent works in ButterKit through its MCP server. The tools are named `app_get_context`, `document_*`, `design_*`, `localization_*` and `asc_*`. When the server connects it sends its own instructions covering coordinates, units and file access, so this skill does not repeat them. This skill covers what the server cannot tell you: how to get connected, what to find out first, the order of work, and the judgment calls that decide whether the result looks good.

## 1. Get connected

If `app_get_context` is available, call it and skip to section 2.

If the ButterKit tools are missing:

1. **Check that the app is installed.**

   ```bash
   ls -d /Applications/ButterKit.app
   ```

   If it is missing, ask before installing anything. Installing software on someone's Mac is their decision. With a yes:

   ```bash
   brew install --cask butterkit
   ```

   Without Homebrew, the user can download it from https://butterkit.app/download or the Mac App Store. The download is free. It needs macOS 26 or later.

2. **Ask the user to turn the server on.** In ButterKit, open **Settings > AI Agents (MCP)** and switch on **Enable MCP Server**. This is an app setting only the user can change. While they are there, ask them to pick an **Agent Import Folder** (see "File access" below).

3. **Add the server to the agent.** It is a stdio server with no arguments and no environment variables. The command is the helper inside the app:

   ```
   /Applications/ButterKit.app/Contents/MacOS/butterkit-mcp
   ```

   Claude Code:

   ```bash
   claude mcp add --scope user butterkit -- /Applications/ButterKit.app/Contents/MacOS/butterkit-mcp
   ```

   Codex, in `~/.codex/config.toml`:

   ```toml
   [mcp_servers.butterkit]
   command = "/Applications/ButterKit.app/Contents/MacOS/butterkit-mcp"
   ```

   Cursor and most other clients, in their MCP config:

   ```json
   {
     "mcpServers": {
       "butterkit": {
         "command": "/Applications/ButterKit.app/Contents/MacOS/butterkit-mcp"
       }
     }
   }
   ```

   Add it for the whole user account so it works in every project, and keep any servers already configured. If the app lives somewhere other than `/Applications`, the helper is at `Contents/MacOS/butterkit-mcp` inside it, and the **Copy Setup Prompt** button in the same Settings tab gives the exact path.

4. **Tell the user if a restart is needed.** Many agents only load new MCP tools in a new session. If the tools still do not appear after adding the server, say so and ask the user to restart, instead of working around it.

ButterKit does not need to be open first. The first tool call launches it.

### File access

ButterKit is sandboxed. It can read images and write exports only inside the Agent Import Folder the user picked, plus its own staging directory. `app_get_context` reports both paths.

If no Agent Import Folder is set and you need to read the user's screenshots or hand back exported files, ask them to pick one. A folder inside the project, such as `marketing/screenshots`, works well because you can read and write there too. Put the raw screenshots inside it before you start.

## 2. Find out what you are making

Call `app_get_context` first. Then settle these before creating anything. Look in the project before asking, and ask about everything you could not find in one message.

- **Is there already a ButterKit document?** Check the open documents and look for `.butterkit` files in the project. Work in the existing one. It holds design decisions the user already made, and starting over throws them away.
- **Where are the raw app screenshots?** They must be real captures of the app, because App Review expects screenshots to show the app in use. Look for existing fastlane or UI test output. If there are none and a simulator is running, capture them:

  ```bash
  xcrun simctl io booted screenshot home.png
  ```

  Never invent or generate app UI to fill a device.
- **Which devices?** iPhone at minimum. Add iPad or others only when the app ships there.
- **Which languages?** Ask, or read the app's existing localizations (`.lproj` folders, `.xcstrings` files).
- **What does the app do, and for whom?** Read the README, the current App Store description, and the screenshots themselves. You need this to write the headlines.
- **Should it be uploaded?** Only upload when the user asked for that.

## 3. Build the set

The server instructions give the tool flow. These points decide the quality:

- **One artboard per screenshot.** Four to six is typical. App Store Connect accepts at most ten per device.
- **Use size presets.** Take the size from `design_list_size_presets` and do not type pixel dimensions. App Store Connect rejects images that are off by a single pixel.
- **Choose a template by looking at it.** Call `design_list_templates` with the artboard's `sizePresetId`, then `design_get_template_preview` on the candidates. Names say little, previews say a lot.
- **Keep one look across the row.** Templates that share a `setLabel` were designed to sit side by side. A mixed row reads as several different apps.
- **Place screenshots the efficient way.** If the raw screenshots sit in locale and device folders, `design_link_screenshot_folder` followed by `design_refresh_screenshots` places every image on the right device in the right language. Otherwise use `design_set_device_screenshot` per device.
- **Get a new document saved early.** `document_create` makes an untitled document, and `document_save` cannot save one because only the user can choose where it goes. Ask the user to save it once with File > Save, then `document_save` works for the rest of the session.

## 4. Write the copy

- **Lead with the benefit.** A headline says what the user gets, in about five words or fewer. A subtitle is optional and stays to one line.
- **Put the strongest screenshots first.** The first two or three show up in App Store search results, so most people never see the rest.
- **One idea per screenshot.** The headline should match what is visible on the device below it.
- **Claim only what the app supports.** Skip rankings, prices, awards and comparisons with named competitors. They can get a listing rejected.

## 5. Look at every artboard

After each round of edits, render with `design_export_preview` and look at the image. A tool call can succeed while the picture is wrong, and the render is the only place that shows.

Check for:

- text that wraps onto too many lines, is clipped, or runs over the device
- the wrong screenshot on a device, or one that looks stretched
- weak contrast between text and background
- one artboard that does not match the rest of the row

Fix layout with font size and padding. The server instructions explain the units.

## 6. Localize

- **Add languages with `localization_add_language`.** Use App Store Connect locale codes such as `de-DE`, `ja` or `pt-BR`. It translates automatically unless you pass `autoTranslate: false`.
- **Translation is queued and finishes in the background.** Before exporting, read a translated artboard with `design_get_artboard`. A text block without a `translatedString` has not been translated yet.
- **Step in when a translation is missing or reads badly.** On-device translation is free but covers fewer languages, and cloud translation needs an API key the user adds in ButterKit. You can see the screenshot and you know the app, so writing the line yourself with `localization_set_translated_text` often gives better marketing copy than a literal translation.
- **Preview the hard cases.** At least one long language (German, Finnish or Russian), one right to left language (Arabic or Hebrew) if present, and one of Chinese, Japanese or Korean if present. When text overflows, shorten the translation first and reduce the size second.
- **Metadata is optional.** `localization_set_metadata` and `localization_translate_metadata` handle the description, promotional text and What's New. Apple's limits are 4,000 characters for the description and What's New, and 170 for promotional text.

## 7. Export

Call `design_export_artboards` with an `outputDir` inside the Agent Import Folder. If you cannot read the files it writes, pass `includePreviews: true`.

ButterKit has a free version and a paid Pro license, and what each includes can change. If an export carries a watermark, or a tool result reports a license limit, say so plainly. Do not crop, cover or work around it.

## 8. Upload to App Store Connect

Upload only when the user asked for it, and confirm right before you do. Name the app, the version and the locales, and make sure the user has seen the exported images. An upload replaces what is on their store listing for that version, and it is not something to do on a guess.

1. `asc_check_credentials`, then `asc_test_connection`.
2. `asc_list_apps` to find the app, then `asc_list_versions` to find a version that is still editable.
3. `asc_upload_screenshots` once per locale. Add `asc_upload_metadata` per locale if metadata is part of the job.

The user sets up App Store Connect credentials in **ButterKit > Settings > Integrations**. Never ask them to paste API keys into the conversation. Uploading does not submit the version for review. If an upload is refused for licensing, pass that on as it is.

## 9. Finish

Call `document_save`. Then tell the user:

- what you made (artboards, sizes, languages)
- where the exported files are
- what was uploaded, if anything
- anything you could not check, such as a language you did not preview

## When something fails

| What you see | Likely cause | What to do |
| --- | --- | --- |
| No ButterKit tools | Server not added, or the agent has not reloaded | Section 1, then ask for a restart |
| "Make sure 'Enable MCP Server' is on" | The server is off in the app | Ask the user to turn it on in Settings > AI Agents (MCP) |
| An image path is refused | The file is outside the Agent Import Folder | Move the file into the folder, or ask the user to pick a folder that contains it |
| `document_save` returns an error on a new document | It has never been saved | Ask the user to save it once with File > Save |
| A result says an argument was not recognized | A misspelled or unsupported parameter | Fix the name and call again. The tool changed nothing for that argument |
| Translations never arrive | No engine covers that language | Write them with `localization_set_translated_text`, or ask the user to add a cloud API key in ButterKit |

Full tool reference: https://butterkit.app/docs/mcp/
