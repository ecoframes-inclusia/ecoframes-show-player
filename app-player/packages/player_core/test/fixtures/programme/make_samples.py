# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

"""Writes the programme and playlist samples of the Show Player's tests (0.33.0, P11y) next to this file:
a programme as Greek Excel saves it ("CSV UTF-8": a byte-order mark, `;`, CRLF, Greek headers), the same
in the older Windows-1253 "CSV", an ICS calendar, and playlists as VLC, Winamp and Windows Media Player
write them. Run again only to change the samples (the tests read the files).

    python app-player\\packages\\player_core\\test\\fixtures\\programme\\make_samples.py
"""
import os

HERE = os.path.dirname(os.path.abspath(__file__))

ROWS = [
    ['Ημερομηνία', 'Ώρα', 'Χώρος', 'Αίθουσα', 'Προβολή', 'Ταινία', 'Πρωτότυπος τίτλος', 'Σκηνοθέτης', 'Διάρκεια', 'Αρχείο',
     'Γλώσσες', 'Υπότιτλοι', 'Εκδοχές ήχου', 'Προσβασιμότητα', 'Q&A', 'Pre-show', 'Χορηγός', 'Σημειώσεις'],
    ['07/10/2026', '21:00', 'Cine Aegli', 'Κεντρική', 'S1', 'Το ποτάμι θυμάται', 'The River Remembers', 'Μ. Παππά', '95',
     'films/river.mkv', 'ελληνικά; αγγλικά', 'EN', 'EL; EN; AD', 'AD, HI', 'Μ. Παππά', 'standard', 'Εταιρεία Δοκιμής', ''],
    ['07/10/2026', '19:00', 'Cine Aegli', 'Κεντρική', 'B1', 'Αλάτι', 'Salt', 'Κ. Λ.', '12', 'films/salt.mkv', 'ελληνικά', '', 'EL', '',
     '', '', '', 'shorts block'],
    ['07/10/2026', '19:00', 'Cine Aegli', 'Κεντρική', 'B1', 'Ελιές', 'Olive Trees', 'Ν. Ρ.', '15', 'films/olive.mkv', 'ελληνικά', '',
     'EL; EN', '', '', '', '', 'shorts block'],
    ['08/10/2026', '00:30', 'Cine Aegli', 'Κεντρική', 'S2', 'Μεταμεσονύχτια', 'Midnight', 'Χ. Ψ.', '80', '', 'αγγλικά', 'EL', 'EN',
     '', '', '', '', 'after midnight: the show day of the 7th'],
    ['08/10/2026', '20:30', 'Θερινός Άνεσις', '', 'S3', 'Η θάλασσα', 'The Sea', 'Ω. Ω.', '1:30', 'films/sea.mkv', 'ελληνικά', '',
     'EL; EN; KIDS', '', '', 'standard', '', ''],
    ['32/10/2026', '25:00', 'Cine Aegli', '', 'S9', 'Λάθος', '', '', 'πολύ', '', '', '', '', '', '', '', '', 'a bad row'],
]


def csv(rows, sep=';'):
    def q(c):
        return '"' + c.replace('"', '""') + '"' if any(x in c for x in (sep, '"', '\n')) else c
    return '\r\n'.join(sep.join(q(c) for c in r) for r in rows) + '\r\n'


with open(os.path.join(HERE, 'programme-excel-utf8.csv'), 'wb') as f:
    f.write(b'\xef\xbb\xbf' + csv(ROWS).encode('utf-8'))
with open(os.path.join(HERE, 'programme-excel-1253.csv'), 'wb') as f:
    f.write(csv(ROWS[:3]).encode('cp1253'))

ICS = '''BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//Festival office//Programme//EL
BEGIN:VTIMEZONE
TZID:Europe/Athens
END:VTIMEZONE
BEGIN:VEVENT
UID:S1@example.org
DTSTART;TZID=Europe/Athens:20261007T210000
DTEND;TZID=Europe/Athens:20261007T223500
SUMMARY:Το ποτάμι θυμάται
LOCATION:Cine Aegli\\, Κεντρική
DESCRIPTION:Σκηνοθέτης: Μ. Παππά\\nΕκδοχές ήχου: EL\\; EN\\; AD\\nQ&A: Μ. Παππά\\nPre-show: standard\\nΑρχείο: films/
 river.mkv
END:VEVENT
BEGIN:VEVENT
UID:S2@example.org
DTSTART:20261007T163000Z
SUMMARY:Ελιές
LOCATION:Cine Aegli - Κεντρική
END:VEVENT
END:VCALENDAR
'''
with open(os.path.join(HERE, 'programme.ics'), 'wb') as f:
    f.write(ICS.replace('\n', '\r\n').encode('utf-8'))

M3U = '''#EXTM3U
#EXTINF:95,The River Remembers
#EXTVLCOPT:start-time=12.5
#EXTVLCOPT:stop-time=5700
films/river.mkv
#EXTINF:-1,Αλάτι
file:///D:/festival/films/salt%20short.mkv
http://example.org/stream.m3u8
'''
with open(os.path.join(HERE, 'vlc.m3u8'), 'w', encoding='utf-8', newline='\n') as f:
    f.write(M3U)
with open(os.path.join(HERE, 'winamp.m3u'), 'wb') as f:
    f.write('#EXTM3U\r\n#EXTINF:720,Αλάτι\r\nfilms\\salt.mkv\r\n'.encode('cp1253'))

XSPF = '''<?xml version="1.0" encoding="UTF-8"?>
<playlist xmlns="http://xspf.org/ns/0/" xmlns:vlc="http://www.videolan.org/vlc/playlist/ns/0/" version="1">
	<title>Λίστα αναπαραγωγής</title>
	<trackList>
		<track>
			<location>file:///D:/festival/films/river.mkv</location>
			<title>The River Remembers</title>
			<duration>5700000</duration>
			<extension application="http://www.videolan.org/vlc/playlist/0">
				<vlc:id>0</vlc:id>
				<vlc:option>start-time=12.5</vlc:option>
				<vlc:option>stop-time=5700</vlc:option>
			</extension>
		</track>
		<track>
			<location>films/olive%20trees.mkv</location>
			<title>Ελιές &amp; λάδι</title>
		</track>
	</trackList>
	<extension application="http://www.videolan.org/vlc/playlist/0">
		<vlc:item tid="0"/>
	</extension>
</playlist>
'''
with open(os.path.join(HERE, 'vlc.xspf'), 'w', encoding='utf-8', newline='\n') as f:
    f.write(XSPF)

PLS = '[playlist]\r\nFile1=films/river.mkv\r\nTitle1=The River Remembers\r\nLength1=5700\r\nFile2=D:\\festival\\films\\salt.mkv\r\nNumberOfEntries=2\r\nVersion=2\r\n'
with open(os.path.join(HERE, 'winamp.pls'), 'w', encoding='utf-8', newline='') as f:
    f.write(PLS)

ASX = '''<ASX VERSION="3.0">
  <TITLE>Festival</TITLE>
  <ENTRY>
    <TITLE>The River Remembers</TITLE>
    <REF HREF="films/river.mkv"/>
    <STARTTIME VALUE="00:00:12.5"/>
    <DURATION VALUE="01:34:47.5"/>
  </ENTRY>
  <Entry><Title>Salt</Title><Ref href="D:\\festival\\films\\salt.mkv" /></Entry>
</ASX>
'''
with open(os.path.join(HERE, 'wmp.asx'), 'w', encoding='utf-8', newline='\n') as f:
    f.write(ASX)
print('written')
