#!/bin/bash
# Doppelklick startet das Werkzeug. Beim ersten Mal: Rechtsklick → Öffnen (macOS fragt einmal nach).
cd "$(dirname "$0")" && /usr/bin/perl ./auswahl-nach-bridge.pl
