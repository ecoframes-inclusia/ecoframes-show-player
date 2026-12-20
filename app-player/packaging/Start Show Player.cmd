@echo off
rem EcoFrames Show Player (festival build): starts the app of this folder with the mpv next to it.
rem A show file dropped on this file opens it; other arguments go to the app (README.txt).
start "" "%~dp0app\ecoframes_show_player.exe" %*
