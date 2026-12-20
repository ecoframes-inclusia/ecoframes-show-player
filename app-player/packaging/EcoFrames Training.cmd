@echo off
rem EcoFrames Training (Show Player 0.49.0, item 14b): practise on a pretend Inclusia that the player starts on this
rem laptop only (127.0.0.1; it needs Python 3), with the five timed tasks. No sound to Inclusia, never the real kit.
rem Close the festival Show Player first. Closing the training window ends the pretend Inclusia too.
start "" "%~dp0app\ecoframes_show_player.exe" --training
