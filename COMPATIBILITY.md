# Mod compatibility on a Mac

This page gives a summary of the [compatibility list](data/compatibility.json) for Hades II mods on [Thunderstore](https://thunderstore.io/c/hades-ii/). h2macmods downloads this list and shows the status of each mod version in **Browse and manage mods**. New results arrive without an app update. For the list format and the rules, see [docs/compatibility-list.md](docs/compatibility-list.md).

Summary date: 2026-12-19. Compatibility list number 9, from 2026-12-19.

## Status of each mod

This table uses the latest mod version in the list for each of the 197 game mods. It does not include the 3 packages that are [not game mods](#not-a-game-mod).

| Result | Mods | Percentage |
|---|---:|---:|
| Passes code checks | 186 | 94.4% |
| Partly works | 3 | 1.5% |
| Does not work | 8 | 4.1% |
| **Total** | **197** | **100.0%** |

Passes code checks means that the scan found nothing in the package files that cannot operate on a Mac. In h2macmods, these mods show the status No problems found or Works.

A person also used 22 mod versions in the game on a Mac. Their main features operated as they do on Windows. For 16 mods, the tested version is the latest version. See [Tested in the game](#tested-in-the-game).

## Limits of these results

- A scan does not start the game. A mod that passes code checks can still have problems in the game.
- A tested result applies only with the same Hell2Pomegranate version and game files. 21 of the tested Works results are for Hell2Pomegranate 0.1.1, and 1 is for 0.3.0. With Hell2Pomegranate 0.3.2, h2macmods shows No problems found for these mods.
- A result applies only to its exact mod version. BanManager 0.3.0, BoonBuddy 1.1.2, DamageMeter 2.9.17, DreamDiveTweaks 1.17.1, LuaMelSkin 0.1.2, and Zagreus Journey 2.0.0 are new versions of tested mods. These new versions have only a scan result.
- AspectYoungMel 1.0.14 has only a scan result. The Hell2Pomegranate problem from the test of 1.0.13 can also occur with 1.0.14.
- On 2026-12-19, list number 9 had a result for the latest version of each Thunderstore package. New mod versions show Not tested in h2macmods until the list has a result for them.

## Tested in the game

These mod versions operated as they do on Windows in a test on a Mac.

| Mod | Version | Hell2Pomegranate |
|---|---|---|
| Jowday-BanManager | 0.2.1 | 0.1.1 |
| Jowday-BoonBuddy | 1.1.0 | 0.1.1 |
| Jowday-DamageMeter | 2.9.16 | 0.1.1 |
| Jowday-ItsComplicated | 0.1.4 | 0.1.1 |
| Jowday-LuaMelSkin | 0.1.0 | 0.3.0 |
| Jowday-Perfectoinist | 0.2.3 | 0.1.1 |
| Jowday-Scyllaphonia | 1.0.1 | 0.1.1 |
| LuaENVY-ENVY | 1.2.1 | 0.1.1 |
| NikkelM-Cosmetics_API | 3.0.2 | 0.1.1 |
| NikkelM-Hades_OST_for_the_Music_Maker | 1.5.4 | 0.1.1 |
| NikkelM-Music_Maker_API | 1.1.0 | 0.1.1 |
| NikkelM-Zagreus_Journey | 1.3.0 | 0.1.1 |
| SGG_Modding-Chalk | 2.1.2 | 0.1.1 |
| SGG_Modding-DemonDaemon | 1.1.1 | 0.1.1 |
| SGG_Modding-ENVY | 1.2.1 | 0.1.1 |
| SGG_Modding-ModUtil | 4.0.1 | 0.1.1 |
| SGG_Modding-ReLoad | 1.0.3 | 0.1.1 |
| SGG_Modding-SJSON | 1.0.3 | 0.1.1 |
| zannc-GodsAPI | 2.1.5 | 0.1.1 |
| zannc-KeepsakeExtender | 2.0.4 | 0.1.1 |
| zannc-SharedKeepsakePort | 1.5.0 | 0.1.1 |
| zerp-DreamDiveTweaks | 1.17.0 | 0.1.1 |

## Partly works

| Mod | Version | What does not work |
|---|---|---|
| schmidtwmark-Hades_2_Competitive_Speedrunning | 0.6.7 | The competitive menu entry does not show. It needs game memory patterns that Hell2Pomegranate does not have on a Mac. |
| zerp-MelSkin | 1.24.0 | Custom color presets do not work. They start a Windows program (colormap.exe) or the "python" command. Install [Jowday-LuaMelSkin](https://thunderstore.io/c/hades-ii/p/Jowday/LuaMelSkin/) for full Mac compatibility. |
| zerp-MelSkinHelper | 0.3.0 | The Windows program (colormap.exe) for MelSkin custom color presets does not work on a Mac. Install [Jowday-LuaMelSkin](https://thunderstore.io/c/hades-ii/p/Jowday/LuaMelSkin/) for full Mac compatibility. |

## Does not work

| Mod | Version | Reason |
|---|---|---|
| ChaosTricks-ChaosTricks_Hades2_TwitchIntegration | 1.1.5 | It needs the ChaosTricks desktop app, which is for Windows. |
| CrazyPenguin-Argus | 1.1.2 | It starts Python with the "python" command. A standard Mac does not have that command. |
| Enderclem-CG3HBuilder | 3.9.3 | It starts a Windows program (cg3h_builder.exe). |
| JakeyJakey-AGON | 0.2.0 | It needs Windows code (AgonGame.dll) and Hades2ModExtension. |
| SW_ZY-handsomer_portrait_replacement | 1.0.1 | The new portraits do not load. Hell2Pomegranate 0.3.0 does not find the image package of this mod. |
| SW_ZY-more_comfortable_cloth | 1.0.4 | The new portraits do not load. Hell2Pomegranate 0.3.0 does not find the image package of this mod. |
| TheNormalnijMods-Coop | 0.1.8 | It needs Windows code (HadesCoopGame.dll) and Hades2ModExtension. |
| TheNormalnijMods-Hades2ModExtension | 0.2.1 | It is Windows code (HadesModNativeExtension.asi). |

## Not a game mod

| Package | Version | Reason |
|---|---|---|
| Hell2Modding-Hell2Modding | 1.0.125 | Hell2Pomegranate replaces Hell2Modding on a Mac. |
| Nikos-hades_2_Auto_Backup | 1.1.1 | It is a separate desktop app for save backups. |
| ebkr-r2modman | 3.2.22 | It is the r2modman installer for Windows. Use h2macmods on a Mac. |

## Update this page

When you change the compatibility list, update this page in the same commit. To find the mod versions that have no result, run this command:

```sh
./scan-compatibility --new
```

## All mod versions in the list

This table has each mod version in compatibility list number 9. It includes earlier versions that users can still have. The Hell2Pomegranate version of each check is in parentheses.

| Mod | Version | Scan result | Test result |
|---|---|---|---|
| 1andonlyWeaver-BoonStacker | 0.5.2 | No problems found (0.1.1) |  |
| 1andonlyWeaver-ProvokingTheFates | 1.0.5 | No problems found (0.1.1) |  |
| Abevol-GoldenPom | 1.0.5 | No problems found (0.1.1) |  |
| Abevol-InGameLogger | 0.0.1 | No problems found (0.1.1) |  |
| Abevol-MultiReward | 1.3.1 | No problems found (0.1.1) |  |
| AbsentShade-MoreWalkies | 1.0.1 | No problems found (0.1.1) |  |
| adamant-ModpackLib | 4.6.0 | No problems found (0.1.1) |  |
| adamantRunPlanner-Run_Planner | 0.13.0 | No problems found (0.1.1) |  |
| adamantSpeedrun-Boonless | 5.0.0 | No problems found (0.1.1) |  |
| adamantSpeedrun-Gameplay_QoL | 5.3.0 | No problems found (0.1.1) |  |
| adamantSpeedrun-InfiniDD | 5.2.1 | No problems found (0.1.1) |  |
| adamantSpeedrun-LiveSplit | 5.3.0 | No problems found (0.1.1) |  |
| adamantSpeedrun-QoL | 5.1.1 | No problems found (0.1.1) |  |
| adamantSpeedrun-Quick_Pause | 1.1.0 | No problems found (0.1.1) |  |
| adamantSpeedrun-Select_First_Hammer | 5.1.1 | No problems found (0.1.1) |  |
| adamantSpeedrun-Speedrun_Modpack | 5.5.0 | No problems found (0.1.1) |  |
| Adicon-RealHecate | 1.0.1 | No problems found (0.1.1) |  |
| aiespion-ChamberChaos | 0.3.0 | No problems found (0.1.1) |  |
| aiespion-Hades_II_Randomizer_Crash_Fix | 1.0.0 | No problems found (0.1.1) |  |
| aiespion-VentiBoon | 0.1.0 | No problems found (0.1.1) |  |
| ARRAY-OnlineCoop | 0.1.10 | No problems found (0.1.1) |  |
| AswehDebrej-Limitless_Poms | 0.1.0 | No problems found (0.1.1) |  |
| BlueRaja-ExtendedAltarOfAshesFixed | 4.0.0 | No problems found (0.1.1) |  |
| BlueRaja-FavorOfTheGods | 4.0.0 | No problems found (0.1.1) |  |
| BlueRaja-IncantationsAPI | 1.0.0 | No problems found (0.1.1) |  |
| BlueRaja-MoreResourcePickups | 1.2.4 | No problems found (0.1.1) |  |
| BlueRaja-NoHammerRestrictions | 1.0.0 | No problems found (0.1.1) |  |
| BlueRaja-NoResourceRestrictions | 1.0.0 | No problems found (0.1.1) |  |
| BrittisH39-Hades2RogueArchipelago | 0.11.0 | No problems found (0.1.1) |  |
| ChaosTricks-ChaosTricks_Hades2_TwitchIntegration | 1.1.5 | Does not work (0.1.1) |  |
| churrnobyl-DionysusImproved | 0.0.2 | No problems found (0.1.1) |  |
| churrnobyl-ThirstOfAWitch | 0.0.5 | No problems found (0.1.1) |  |
| churrnobyl-TyphonHealth | 0.0.1 | No problems found (0.1.1) |  |
| Coyh0Mods-Hades_II_Boon_Advisor | 0.2.0 | No problems found (0.1.1) |  |
| CrazyPenguin-Argus | 1.1.2 | Does not work (0.1.1) |  |
| Dannyj1-Build_Shuffler | 1.0.0 | No problems found (0.1.1) |  |
| Dannyj1-Hades_II_Randomizer | 1.6.0 | No problems found (0.1.1) |  |
| DDberry-Axe_Block | 1.0.0 | No problems found (0.1.1) |  |
| DDberry-Dx2_Enemies | 0.3.1 | No problems found (0.1.1) |  |
| DDberry-Dx2_Weapons | 0.10.0 | No problems found (0.1.1) |  |
| DDberry-Portal_Cast | 1.0.0 | No problems found (0.1.1) |  |
| DDberry-Shadow_Sprint | 2.0.1 | No problems found (0.1.1) |  |
| DDberry-Torch_Walk_Anim | 1.2.0 | No problems found (0.1.1) |  |
| DDberry-Zig_Zag | 1.0.0 | No problems found (0.1.1) |  |
| dramtic_word-ArcanaTuner | 1.0.3 | No problems found (0.1.1) |  |
| dramtic_word-ArcanaTuner | 1.0.4 | No problems found (0.1.2) |  |
| dramtic_word-ArcanaTuner | 1.0.6 | No problems found (0.3.0) |  |
| dramtic_word-FearRandomizer | 1.2.10 | No problems found (0.1.1) |  |
| dramtic_word-FearRandomizer | 1.2.12 | No problems found (0.1.2) |  |
| ebkr-r2modman | 3.2.21 | Not a game mod (0.1.1) |  |
| ebkr-r2modman | 3.2.22 | Not a game mod (0.3.0) |  |
| ellomenop-BigRedPauseButton | 0.0.2 | No problems found (0.1.1) |  |
| ellomenop-EyeSafe | 0.0.6 | No problems found (0.1.1) |  |
| ellomenop-LootChoiceExtension | 1.0.0 | No problems found (0.1.1) |  |
| ellomenop-MoreStartingBoonChoices | 0.0.2 | No problems found (0.1.1) |  |
| ellomenop-RealWorldClock | 0.0.3 | No problems found (0.1.1) |  |
| Enderclem-CG3HBuilder | 3.9.3 | Does not work (0.1.1) |  |
| erumi321-Blind_Accessibility | 0.4.2 | No problems found (0.1.1) |  |
| erumi321-Hades_2_TOLk_Compatibility | 1.0.2 | No problems found (0.1.1) |  |
| erumi321-UILibrary | 0.2.1 | No problems found (0.1.1) |  |
| Favenom-Longer_Runs | 1.1.1 | No problems found (0.1.1) |  |
| FlatArther-HadesIIAccess | 0.6.1 | No problems found (0.1.1) |  |
| Fr4nsson-ErisBuffDisabler | 1.0.0 | No problems found (0.1.1) |  |
| FreeTheNipple-FreeTheNippleEdition2026 | 1.2.1 | No problems found (0.1.1) |  |
| FreeTheNippleEdition-FreeTheNippleEdition | 1.1.13 | No problems found (0.1.1) |  |
| Gunjou-Hades_II_Approval_Process | 0.1.0 | No problems found (0.1.1) |  |
| HadesSpeedrunning-PrintUtil | 0.0.1 | No problems found (0.1.1) |  |
| HadesSpeedrunning-SpeedrunTimer | 0.0.3 | No problems found (0.1.1) |  |
| Hell2Modding-Hell2Modding | 1.0.125 | Not a game mod (0.1.1) |  |
| hortWizard-SkipHarvestMinigames | 1.1.0 | No problems found (0.1.1) |  |
| HotStreak-More_Infusion_Scaling | 1.0.1 | No problems found (0.1.1) |  |
| JakeyJakey-AGON | 0.2.0 | Does not work (0.1.1) |  |
| JarlUlsfark-AspectYoungMel | 1.0.13 | No problems found (0.1.1) | Partly works (0.3.0) |
| JarlUlsfark-AspectYoungMel | 1.0.14 | No problems found (0.3.0) |  |
| JarlUlsfark-CommunityPortraitMod | 1.0.0 | No problems found (0.1.1) |  |
| JarlUlsfark-CommunityPortraitMod | 1.1.0 | No problems found (0.3.0) |  |
| JarlUlsfark-CommunityPortraitMod | 1.2.0 | No problems found (0.3.2) |  |
| JarlUlsfark-H2NickCage | 1.0.0 | No problems found (0.1.1) |  |
| JarlUlsfark-Horde_Mode | 1.0.1 | No problems found (0.1.1) |  |
| JarlUlsfark-MelinoeCallsForAid | 1.0.6 | No problems found (0.1.1) |  |
| JarlUlsfark-MelinoeCallsForAid | 1.0.7 | No problems found (0.3.0) |  |
| JarlUlsfark-SilenceMelinoeHelperMod | 1.1.0 | No problems found (0.1.1) |  |
| JarlUlsfark-SilenceMelinoeHelperMod | 1.2.0 | No problems found (0.3.0) |  |
| JarlUlsfark-SpawnEncounter | 1.0.0 | No problems found (0.3.0) |  |
| JarlUlsfark-SpawnEnemy | 0.3.1 | No problems found (0.1.1) |  |
| JarlUlsfark-SpawnLocation | 0.2.0 | No problems found (0.1.1) |  |
| JarlUlsfark-ThomasTheTrain | 1.0.0 | No problems found (0.1.1) |  |
| JarlUlsfark-ThreeWayDevotion | 1.1.0 | No problems found (0.1.1) |  |
| JarlUlsfark-Tools_of_the_Trade | 1.0.9 | No problems found (0.1.1) |  |
| JarlUlsfark-UnderworldRites | 0.1.5 | No problems found (0.1.1) |  |
| Jowday-BanManager | 0.2.1 | No problems found (0.1.1) | Works (0.1.1) |
| Jowday-BanManager | 0.3.0 | No problems found (0.3.2) |  |
| Jowday-BoonBuddy | 1.1.0 | No problems found (0.1.1) | Works (0.1.1) |
| Jowday-BoonBuddy | 1.1.2 | No problems found (0.3.2) |  |
| Jowday-DamageMeter | 2.9.16 | No problems found (0.1.1) | Works (0.1.1) |
| Jowday-DamageMeter | 2.9.17 | No problems found (0.3.0) |  |
| Jowday-ItsComplicated | 0.1.4 | No problems found (0.1.1) | Works (0.1.1) |
| Jowday-LuaMelSkin | 0.1.0 | No problems found (0.3.0) | Works (0.3.0) |
| Jowday-LuaMelSkin | 0.1.2 | No problems found (0.3.2) |  |
| Jowday-Perfectoinist | 0.2.3 | No problems found (0.1.1) | Works (0.1.1) |
| Jowday-Scyllaphonia | 1.0.1 | No problems found (0.1.1) | Works (0.1.1) |
| Juggler95-NoAphrodite | 1.0.2 | No problems found (0.1.1) |  |
| Lirin-Blind_Accessibility | 1.0.7 | No problems found (0.1.1) |  |
| Lirin-Hades_2_TOLk_Compatibility | 2.0.0 | No problems found (0.1.1) |  |
| LuaENVY-ENVY | 1.2.1 | No problems found (0.1.1) | Works (0.1.1) |
| MarcoAntolini-FatedEncounters | 0.4.0 | No problems found (0.1.1) |  |
| mozzarellathicc-Aspect_of_Momus_Buffs | 1.0.0 | No problems found (0.1.1) |  |
| mozzarellathicc-Reroll_Hammers | 1.0.2 | No problems found (0.1.1) |  |
| mozzarellathicc-Static_Reroll_Cost | 1.0.0 | No problems found (0.1.1) |  |
| NikkelM-Charons_Tip_Jar | 1.6.3 | No problems found (0.1.1) |  |
| NikkelM-Coloured_Biome_Map | 1.0.0 | No problems found (0.1.1) |  |
| NikkelM-Cosmetics_API | 3.0.2 | No problems found (0.1.1) | Works (0.1.1) |
| NikkelM-Crossroads_Singing_Silver_Sisters | 1.0.2 | No problems found (0.1.1) |  |
| NikkelM-Crossroads_Singing_Sirens | 3.0.1 | No problems found (0.1.1) |  |
| NikkelM-Disable_Achievements | 1.1.0 | No problems found (0.1.1) |  |
| NikkelM-Discord_Rich_Presence | 1.0.1 | No problems found (0.1.1) |  |
| NikkelM-Dracon_Familiar | 1.0.0 | No problems found (0.3.0) |  |
| NikkelM-Hades_OST_for_the_Music_Maker | 1.5.4 | No problems found (0.1.1) | Works (0.1.1) |
| NikkelM-Hidden_Health_Bars | 1.1.0 | No problems found (0.1.1) |  |
| NikkelM-Music_Maker_API | 1.1.0 | No problems found (0.1.1) | Works (0.1.1) |
| NikkelM-Object_Inspector | 0.1.1 | No problems found (0.1.1) |  |
| NikkelM-Randomize_Favorite_Songs | 3.0.7 | No problems found (0.1.1) |  |
| NikkelM-Resources_In_Chaos_Trials | 1.1.0 | No problems found (0.1.1) |  |
| NikkelM-Stay_In_Your_Lane | 1.0.0 | No problems found (0.1.1) |  |
| NikkelM-Vow_of_Paused_Time | 1.1.3 | No problems found (0.1.1) |  |
| NikkelM-Zagreus_Journey | 1.3.0 | No problems found (0.1.1) | Works (0.1.1) |
| NikkelM-Zagreus_Journey | 2.0.0 | No problems found (0.3.0) |  |
| Nikos-hades_2_Auto_Backup | 1.1.1 | Not a game mod (0.1.1) |  |
| PonyWarrior-Colorblind | 0.1.3 | No problems found (0.1.1) |  |
| PonyWarrior-PonyAltar | 0.6.2 | No problems found (0.1.1) |  |
| PonyWarrior-PonyAO | 0.5.9 | No problems found (0.1.1) |  |
| PonyWarrior-PonyMenu | 0.12.3 | No problems found (0.1.1) |  |
| PonyWarrior-PonyQOL2 | 0.9.10 | No problems found (0.1.1) |  |
| Poplinp-Haha_No | 1.0.1 | No problems found (0.1.1) |  |
| ReadEmAndWeep-Extra_Arcana_Layout_Slots | 0.0.2 | No problems found (0.1.1) |  |
| ReadEmAndWeep-Flip_the_Arcana_Mod | 3.0.18 | No problems found (0.1.1) |  |
| ReadEmAndWeep-More_Elemental_Boons_Mod | 1.0.8 | No problems found (0.1.1) |  |
| ReadEmAndWeep-Nightmare_Fear | 1.2.30 | No problems found (0.1.1) |  |
| ReadEmAndWeep-Save_Saver | 1.0.2 | No problems found (0.1.1) |  |
| RedMarbles-CentaurNoMore | 0.1.1 | No problems found (0.1.1) |  |
| RoboBro-Meligrowe | 1.0.7 | No problems found (0.1.1) |  |
| SandwichietheTeam-FreshFileSpeedrunningMod | 1.0.0 | No problems found (0.1.1) |  |
| SandwichietheTeam-FreshFileSurface | 1.0.3 | No problems found (0.1.1) |  |
| schmidtwmark-Hades_2_Competitive_Speedrunning | 0.6.7 | Partly works (0.1.1) |  |
| SGG_Modding-Chalk | 2.1.2 | No problems found (0.1.1) | Works (0.1.1) |
| SGG_Modding-DemonDaemon | 1.1.1 | No problems found (0.1.1) | Works (0.1.1) |
| SGG_Modding-ENVY | 1.2.1 | No problems found (0.1.1) | Works (0.1.1) |
| SGG_Modding-Hades2GameDef | 2.1.0 | No problems found (0.1.1) |  |
| SGG_Modding-ModUtil | 4.0.1 | No problems found (0.1.1) | Works (0.1.1) |
| SGG_Modding-ReLoad | 1.0.3 | No problems found (0.1.1) | Works (0.1.1) |
| SGG_Modding-SeerSuite | 1.0.4 | No problems found (0.1.1) |  |
| SGG_Modding-SJSON | 1.0.3 | No problems found (0.1.1) | Works (0.1.1) |
| shadowofdoom-ArcanaQOL | 1.0.1 | No problems found (0.1.1) |  |
| shadowofdoom-FirstGodPerfect | 2.1.2 | No problems found (0.1.1) |  |
| Siuhnexus-BountyAPI | 1.0.1 | No problems found (0.1.1) |  |
| Siuhnexus-EndlessNight | 1.1.3 | No problems found (0.1.1) |  |
| SMarBe-Improved_Boon_Info_UI | 1.4.0 | No problems found (0.1.1) |  |
| SMarBe-Random_Starting_Keepsake | 1.0.1 | No problems found (0.1.1) |  |
| SMarBe-Run_Boon_Overview | 1.2.0 | No problems found (0.1.1) |  |
| SMarBe-Weapon_Loadouts | 1.0.2 | No problems found (0.1.1) |  |
| SW_ZY-handsomer_portrait_replacement | 1.0.1 | No problems found (0.1.1) | Does not work (0.3.0) |
| SW_ZY-more_comfortable_cloth | 1.0.4 | No problems found (0.1.1) | Does not work (0.3.0) |
| SWu-BoonEdits | 1.5.3 | No problems found (0.1.1) |  |
| SWu-BoonEdits | 1.6.2 | No problems found (0.1.2) |  |
| SWu-BoonEdits | 1.7.1 | No problems found (0.3.0) |  |
| SWu-BoonEdits | 1.7.2 | No problems found (0.3.0) |  |
| SWu-BoonEdits | 1.8.0 | No problems found (0.3.2) |  |
| SWu-MoreDuosMod | 1.5.3 | No problems found (0.1.1) |  |
| SWu-MoreDuosMod | 1.6.2 | No problems found (0.1.2) |  |
| SWu-MoreDuosMod | 1.7.1 | No problems found (0.3.0) |  |
| SWu-MoreDuosMod | 1.7.2 | No problems found (0.3.0) |  |
| SWu-MoreDuosMod | 1.8.0 | No problems found (0.3.2) |  |
| TheNormalnijMods-Coop | 0.1.8 | Does not work (0.1.1) |  |
| TheNormalnijMods-Hades2ModExtension | 0.2.1 | Does not work (0.1.1) |  |
| thevdude-Haha_Yes | 1.0.1 | No problems found (0.1.1) |  |
| Threecreepio-Practise | 0.1.7 | No problems found (0.1.1) |  |
| tpill90-FasterRoomTransitions | 1.0.0 | No problems found (0.1.1) |  |
| TrevTheModder-InstantOmegaCast | 1.0.0 | No problems found (0.1.1) |  |
| TrevTheModder-Nemesis_Skill_Issue | 1.0.4 | No problems found (0.1.1) |  |
| wekyisme0920-CrossroadsFeast | 0.3.56 | No problems found (0.3.0) |  |
| wekyisme0920-CrossroadsFeast | 0.3.57 | No problems found (0.3.2) |  |
| Winctran-NudeMelinoe | 1.2.0 | No problems found (0.1.1) |  |
| Wistiti-HermesDuos | 1.1.1 | No problems found (0.1.1) |  |
| Wistiti-WrathOfOlympus | 2.4.3 | No problems found (0.1.1) |  |
| zannc-Droppable_Gods | 3.0.9 | No problems found (0.1.1) |  |
| zannc-GodsAPI | 2.1.5 | No problems found (0.1.1) | Works (0.1.1) |
| zannc-KeepsakeChambers | 1.0.3 | No problems found (0.1.1) |  |
| zannc-KeepsakeExtender | 2.0.4 | No problems found (0.1.1) | Works (0.1.1) |
| zannc-KeepsakePort | 3.0.1 | No problems found (0.1.1) |  |
| zannc-SharedKeepsakePort | 1.5.0 | No problems found (0.1.1) | Works (0.1.1) |
| zannc-The_One_God | 1.0.5 | No problems found (0.1.1) |  |
| zerp-AspectExtender | 0.1.1 | No problems found (0.1.1) |  |
| zerp-BoonOverflowFix | 1.0.2 | No problems found (0.1.1) |  |
| zerp-BossRush | 0.3.5 | No problems found (0.1.1) |  |
| zerp-CauldronFishing | 0.0.6 | No problems found (0.1.1) |  |
| zerp-Cerberus_Familiar | 0.7.0 | No problems found (0.1.1) |  |
| zerp-ChaoticDreams | 0.1.1 | No problems found (0.1.1) |  |
| zerp-DebugDrawCompanion | 0.2.3 | No problems found (0.1.1) |  |
| zerp-DisableFullscreenEffects | 0.3.0 | No problems found (0.1.1) |  |
| zerp-DreamDiveTweaks | 1.17.0 | No problems found (0.1.1) | Works (0.1.1) |
| zerp-DreamDiveTweaks | 1.17.1 | No problems found (0.3.0) |  |
| zerp-Extended_NPC_Encounters | 0.8.0 | No problems found (0.1.1) |  |
| zerp-Extended_NPC_Encounters | 0.9.0 | No problems found (0.3.2) |  |
| zerp-Familiar_Costume_Randomizer | 1.4.0 | No problems found (0.1.1) |  |
| zerp-FastMenuTransitions | 0.1.0 | No problems found (0.1.1) |  |
| zerp-GameOverScreen | 1.1.5 | No problems found (0.1.1) |  |
| zerp-God_Banner | 0.1.1 | No problems found (0.1.1) |  |
| zerp-HexReroll | 1.0.2 | No problems found (0.1.1) |  |
| zerp-Invulnerability_Identifier | 0.0.3 | No problems found (0.1.1) |  |
| zerp-LowOpacityTexturePack | 0.0.4 | No problems found (0.1.1) |  |
| zerp-MainMenuRestoration | 1.0.2 | No problems found (0.1.1) |  |
| zerp-MelSkin | 1.23.0 | Partly works (0.1.1) |  |
| zerp-MelSkin | 1.24.0 | Partly works (0.3.2) |  |
| zerp-MelSkinHelper | 0.2.0 | Partly works (0.1.1) |  |
| zerp-MelSkinHelper | 0.3.0 | Partly works (0.3.2) |  |
| zerp-More_Dash_Boons | 1.6.4 | No problems found (0.1.1) |  |
| zerp-More_Dash_Boons | 1.6.6 | No problems found (0.3.0) |  |
| zerp-MoreFeaturedSirens | 1.0.1 | No problems found (0.1.1) |  |
| zerp-MultiDressHelper | 1.1.0 | No problems found (0.1.1) |  |
| zerp-NPCRoomRandomizer | 0.4.11 | No problems found (0.1.1) |  |
| zerp-Oops_all_Chaos | 1.0.0 | No problems found (0.1.1) |  |
| zerp-PetAnywhere | 1.1.1 | No problems found (0.1.1) |  |
| zerp-RGBnoe | 1.2.1 | No problems found (0.1.1) |  |
| zerp-ShopQOL | 1.1.0 | No problems found (0.1.1) |  |
| zerp-SkipRewards | 1.0.1 | No problems found (0.1.1) |  |
| zerp-StrengthOrDeath | 1.0.1 | No problems found (0.1.1) |  |
| zerp-WeaponFusion | 1.9.0 | No problems found (0.1.1) |  |
| zerp-WeaponFusion | 1.10.0 | No problems found (0.3.0) |  |
| zerp-WeaponFusion | 1.10.1 | No problems found (0.3.2) |  |
| zerp-WeaponModelSwap | 1.0.0 | No problems found (0.3.0) |  |
| zerp-WeaponModelSwap | 1.1.0 | No problems found (0.3.0) |  |
