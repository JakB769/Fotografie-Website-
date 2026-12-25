#!/usr/bin/perl
# Auswahl nach Bridge
# Holt die Bewertungen eines Kunden aus der Fotogalerie und schreibt sie in deine Original-Fotos,
# damit Adobe Bridge sie anzeigt:
#   Sterne      -> Bewertung (xmp:Rating)
#   ♥ Auswahl   -> Etikett "Auswahl" (xmp:Label, in Bridge die rote Farbe)
#   Kommentar   -> IPTC "Anweisungen" (photoshop:Instructions), Präfix "Kunde:"
# Alle übrigen Metadaten (Copyright, Kamera, Camera-Raw-Einstellungen …) bleiben unverändert.
# RAW-Dateien bekommen die Angaben in ihre .xmp-Begleitdatei (wie Bridge/Camera Raw es auch machen),
# JPG/TIFF/PSD/DNG direkt in die Datei. Vor der ersten Änderung wird eine Sicherung angelegt.
use strict; use warnings; use utf8;
use FindBin; use lib "$FindBin::Bin/lib";
use Image::ExifTool; use JSON::PP; use File::Copy qw(copy); use File::Path qw(make_path); use File::Basename; use Encode qw(encode decode);
# Pfade bleiben durchgehend Bytes (wie macOS sie liefert); nur für Anzeige/HTML wird dekodiert.
binmode STDOUT, ':utf8';

# ---- Einstellungen ----
my $LABEL = $ENV{BRIDGE_LABEL} || "Auswahl";   # englisches Bridge: "Select"
my $SB  = "https://aziebljrutkglavifpyt.supabase.co";
my $KEY = "sb_publishable_AkyChMsFoYxUoc_spAIYCA_qaFpfDaS";
my $SITE = "https://jakb769.github.io/Fotografie-Website-/";
my %RAW = map { $_ => 1 } qw(arw cr2 cr3 crw nef nrw raf orf rw2 pef srw x3f 3fr iiq erf mef mos raw rwl srf sr2 kdc dcr);
my %EMB = map { $_ => 1 } qw(jpg jpeg tif tiff psd psb dng heic heif png);

sub ask {   # Dialog per AppleScript; im Test über Umgebungsvariablen
  my ($envname, $script) = @_;
  return $ENV{$envname} if defined $ENV{$envname} && length $ENV{$envname};
  open(my $fh, '-|', 'osascript', '-e', encode('UTF-8', $script)) or die "osascript fehlt\n";
  local $/; my $r = <$fh>; close $fh; exit 0 if $?; $r =~ s/[\r\n]+\z//; return $r;   # $/ ist hier undef, chomp würde nichts entfernen
}
# Läuft das Werkzeug in der Mac-App, zeigt die App Fortschritt und Meldungen an (über PROGRESS_FILE)
my $PF = $ENV{PROGRESS_FILE};
sub pf_write { my ($file, $mode, $t) = @_; open(my $fh, $mode, $file) or return; binmode $fh; print $fh encode('UTF-8', $t); close $fh; }
my $t0 = time;
sub progress { my ($n, $total, $name) = @_; return unless $PF;
  my $rest = ''; if ($n > 2) { my $s = int((time - $t0) / ($n - 1) * ($total - $n + 1)); $rest = $s >= 60 ? sprintf(' · noch ca. %d Min.', int($s / 60 + 0.5)) : sprintf(' · noch ca. %d Sek.', $s < 5 ? 5 : $s) }
  pf_write($PF, '>>', "p\t$n\t$total\tFoto $n von $total: $name$rest\n"); }
sub say_dialog { my ($t) = @_; if ($PF) { pf_write("$PF.msg", '>', $t); return } return if $ENV{NO_DIALOG}; $t =~ s/(["\\])/\\$1/g; system('osascript', '-e', encode('UTF-8', qq{display dialog "$t" buttons {"OK"} default button 1 with title "Auswahl nach Bridge"})); }

my $link = ask('GALLERY_LINK', 'text returned of (display dialog "Kundenlink der Galerie einfügen (oder nur den Code nach g=):" default answer "" with title "Auswahl nach Bridge")');
my ($token) = $link =~ /(?:[?&]g=)?([0-9a-f]{16,})/i or do { say_dialog("Im Link wurde kein Galerie-Code gefunden."); exit 1 };
my $dir = ask('PHOTO_DIR', 'POSIX path of (choose folder with prompt "Ordner mit deinen Original-Fotos (RAW oder JPG) auswählen:")');
$dir =~ s{/+$}{};
my $dirShow = decode('UTF-8', $dir);
-d $dir or do { say_dialog("Ordner nicht gefunden: $dirShow"); exit 1 };

# ---- Galerie laden ----
my $json = do {
  open(my $fh, '-|', 'curl', '-s', '--fail', '-X', 'POST', "$SB/rest/v1/rpc/client_gallery",
       '-H', "apikey: $KEY", '-H', 'Content-Type: application/json', '-d', encode_json({ p_token => $token })) or die;
  local $/; my $r = <$fh>; close $fh; $r };
my $g = eval { decode_json($json) };
unless ($g && ref $g eq 'HASH') { say_dialog("Galerie nicht gefunden. Stimmt der Link? Ist der Mac online?"); exit 1 }
my @photos = grep { ($_->{kind} || 'preview') ne 'final' } @{ $g->{photos} || [] };

# ---- Originale im Ordner (und eine Ebene darunter) nach Dateiname ohne Endung ----
my %files;
for my $f (glob("\Q$dir\E/* \Q$dir\E/*/*")) {
  next unless -f $f; my ($b, undef, $ext) = fileparse($f, qr/\.[^.]*$/); $ext = lc substr($ext, 1);
  next unless $RAW{$ext} || $EMB{$ext}; next if $f =~ m{/_Sicherung vor Bridge/};
  push @{ $files{lc $b} }, $f;
}

my $bak = "$dir/_Sicherung vor Bridge";
my (@done, @missing, %seen);
my $et = Image::ExifTool->new; $et->Options(Charset => 'UTF8');
my $total = grep { $_->{picked} || $_->{stars} || ($_->{comment} // '') ne '' } @photos; my $n = 0;
for my $p (@photos) {
  my $want = $p->{picked} || $p->{stars} || ($p->{comment} // '') ne '';
  progress(++$n, $total, $p->{filename}) if $want;
  my ($base) = $p->{filename} =~ /^(.*?)(?:\.[^.]*)?$/;
  my $hits = $files{lc $base};
  unless ($hits) { push @missing, $p->{filename} if $want; next }
  for my $f (@$hits) {
    my ($b, $d, $ext) = fileparse($f, qr/\.[^.]*$/); $ext = lc substr($ext, 1);
    # Bei RAW + JPG mit gleichem Namen beide markieren, damit Bridge sie zusammen zeigt
    my $target = $RAW{$ext} ? "$d$b.xmp" : $f;
    next if $seen{$target}++;
    my $exists = -e $target;
    next if !$want && !$exists;
    # aktuellen Stand lesen, um nur unsere Felder zu ändern
    my $info = $exists ? $et->ImageInfo($target, 'XMP-xmp:Label', 'XMP-photoshop:Instructions', 'XMP-xmp:Rating') : {};
    my $oldLabel = $info->{Label} // ''; my $oldInstr = $info->{Instructions} // '';
    utf8::decode($oldLabel); utf8::decode($oldInstr);
    my $w = Image::ExifTool->new; $w->Options(Charset => 'UTF8', IgnoreMinorErrors => 1);
    $w->SetNewValue('XMP-xmp:Rating' => $p->{stars}) if $p->{stars};
    $w->SetNewValue('XMP-xmp:Rating' => 0) if !$p->{stars} && $exists && defined $info->{Rating} && $ENV{CLEAR_RATING};
    if ($p->{picked}) { $w->SetNewValue('XMP-xmp:Label' => $LABEL) }
    elsif ($oldLabel eq $LABEL) { $w->SetNewValue('XMP-xmp:Label' => undef) }
    # Kommentar: eigenen Text in "Anweisungen" behalten, nur den Teil "Kunde: …" ersetzen
    (my $own = $oldInstr) =~ s/\s*(?:\|\s*)?Kunde: .*$//s;
    my $c = $p->{comment} // ''; $c =~ s/\s+/ /g; $c =~ s/^\s+|\s+$//g;
    my $new = join(' | ', grep { length } $own, ($c ne '' ? "Kunde: $c" : ()));
    $w->SetNewValue('XMP-photoshop:Instructions' => ($new eq '' ? undef : $new)) if $new ne $oldInstr;
    # Sicherung (einmalig je Datei) vor dem ersten Schreiben
    if ($exists) { my $bk = "$bak/" . substr($target, length($dir) + 1); unless (-e $bk) { make_path(dirname($bk)); copy($target, $bk) or die "Sicherung fehlgeschlagen: $target\n" } }
    my $res = $exists ? $w->WriteInfo($target) : $w->WriteInfo(undef, $target, 'XMP');
    if ($res == 0) { push @missing, "$p->{filename} (Fehler: " . ($w->GetValue('Error') // '?') . ")"; next }
    push @done, { %$p, file => decode('UTF-8', substr($f, length($dir) + 1)) };
  }
}

# ---- Übersicht für den zweiten Bildschirm ----
my $esc = sub { my $s = shift // ''; $s =~ s/&/&amp;/g; $s =~ s/</&lt;/g; $s =~ s/>/&gt;/g; $s =~ s/"/&quot;/g; $s };
my $pub = sub { "$SB/storage/v1/object/public/fotos/" . join('/', map { my $x = $_; $x =~ s/([^A-Za-z0-9._~-])/sprintf('%%%02X', ord $1)/ge; $x } split m{/}, shift) };
my $norm = sub { my ($b) = $_[0] =~ /^(.*?)(?:\.[^.]*)?$/; $b = lc $b; $b =~ s/[^a-z0-9]//g; $b };
# Daten aller Erstauswahl-Fotos für die Mitlauf-Ansicht (folgt dem Foto, das gerade in Camera Raw offen ist)
my $liveData = JSON::PP->new->ascii->encode([ map { { n => $norm->($_->{filename}), f => $_->{filename}, s => $_->{stars} || 0, p => $_->{picked} ? 1 : 0, c => $_->{comment} // '', i => $pub->($_->{path}) } } @photos ]);
$liveData =~ s{</}{<\\/}g;
my %one; my @sel = grep { !$one{$_->{id}}++ && ($_->{picked} || $_->{stars} || ($_->{comment} // "") ne "") } @done;
@sel = sort { ($b->{picked} <=> $a->{picked}) || (($b->{comment}//'') ne '') <=> (($a->{comment}//'') ne '') || ($b->{stars} <=> $a->{stars}) || ($a->{filename} cmp $b->{filename}) } @sel;
my $title = $g->{title} // 'Galerie'; my $nPick = grep { $_->{picked} } @sel; my $nCom = grep { ($_->{comment}//'') ne '' } @sel;
my $html = qq{<!DOCTYPE html><html lang="de"><head><meta charset="utf-8"><title>Auswahl – } . $esc->($title) . qq{</title><style>
body{margin:0;background:#111;color:#ececec;font:15px -apple-system,Helvetica,sans-serif;padding:28px 32px}
h1{font-weight:300;font-size:32px;margin:0 0 4px}.m{color:#8e8e8e;margin-bottom:20px}
.f{display:flex;gap:6px;margin-bottom:18px}.f button{background:#222;border:1px solid #333;color:#ccc;border-radius:6px;padding:6px 12px;cursor:pointer}.f button.on{background:#ececec;color:#111}
.g{display:grid;grid-template-columns:repeat(auto-fill,minmax(300px,1fr));gap:14px}
.c{background:#1a1a1a;border:1px solid #2a2a2a;border-radius:10px;overflow:hidden}.c img{width:100%;aspect-ratio:3/2;object-fit:contain;background:#0b0b0b;display:block}
.b{padding:10px 12px}.n{font-weight:600;user-select:all}.s{color:#c9a45c;letter-spacing:1px}.p{color:#fff;margin-left:6px}
.k{margin-top:8px;padding:8px 10px;border-left:3px solid #c9a45c;background:#222;border-radius:4px;font-size:16px;line-height:1.4}
.x{color:#e08a7d}.hide{display:none!important}
.live{display:flex;gap:24px;align-items:stretch;background:#181818;border:1px solid #2c2c2c;border-radius:12px;padding:16px;margin-bottom:26px;height:62vh}
.live img{flex:1.6;min-width:0;height:100%;object-fit:contain;background:#0b0b0b;border-radius:8px}
.li{flex:1;min-width:280px;display:flex;flex-direction:column;gap:14px;overflow:auto}
.lt{color:#8e8e8e;font-size:12px;letter-spacing:2px;text-transform:uppercase}.ln{font-size:26px;font-weight:600}
.ls{font-size:40px;color:#c9a45c;letter-spacing:4px}.ls i{color:#3a3a3a;font-style:normal}.lp{font-size:20px}
.lk{font-size:26px;line-height:1.35;padding:14px 16px;border-left:4px solid #c9a45c;background:#222;border-radius:6px}
.c.cur{outline:2px solid #c9a45c}</style></head><body>
<div class="live hide" id="live"><img id="limg" alt=""><div class="li"><div class="lt">Gerade in Camera Raw</div><div class="ln" id="lname"></div><div class="ls" id="lstars"></div><div class="lp" id="lpick"></div><div id="lcom"></div></div></div>
<div class="m hide" id="lstate" style="margin-bottom:14px"></div>
<h1>} . $esc->($title) . qq{</h1><div class="m">} . ($g->{client_name} ? 'Auswahl von ' . $esc->($g->{client_name}) . ' · ' : '') . qq{$nPick ausgewählt · $nCom mit Kommentar · Ordner: } . $esc->($dirShow) . qq{</div>}
 . ($g->{client_note} ? '<div class="k" style="margin-bottom:20px">Nachricht: ' . $esc->($g->{client_note}) . '</div>' : '')
 . (@missing ? '<div class="k x" style="margin-bottom:20px">Nicht im Ordner gefunden: ' . $esc->(join(', ', @missing)) . '</div>' : '')
 . qq{<div class="f"><button class="on" data-f="all">Alle</button><button data-f="pick">♥ Auswahl</button><button data-f="com">💬 Mit Kommentar</button></div><div class="g">};
for my $p (@sel) {
  $html .= sprintf(qq{<div class="c" data-n="%s" data-pick="%d" data-com="%d"><img loading="lazy" src="%s"><div class="b"><span class="n">%s</span> <span class="s">%s</span>%s<div class="m" style="margin:2px 0 0;font-size:12px">%s</div>%s</div></div>},
    $norm->($p->{filename}), $p->{picked} ? 1 : 0, ($p->{comment}//'') ne '' ? 1 : 0, $pub->($p->{thumb_path}), $esc->($p->{filename}), '★' x ($p->{stars}||0),
    $p->{picked} ? '<span class="p">♥</span>' : '', $esc->($p->{file}), ($p->{comment}//'') ne '' ? '<div class="k">' . $esc->($p->{comment}) . '</div>' : '');
}
$html .= q{</div><script>document.querySelector(".f").onclick=e=>{const f=e.target.dataset.f;if(!f)return;document.querySelectorAll(".f button").forEach(b=>b.classList.toggle("on",b===e.target));document.querySelectorAll(".c").forEach(c=>c.style.display=f==="all"||(f==="pick"&&c.dataset.pick==="1")||(f==="com"&&c.dataset.com==="1")?"":"none")}</script>
<script>const D=} . $liveData . q{;
const norm=s=>s.toLowerCase().replace(/[^a-z0-9]/g,"");
const loose=s=>s.replace(/o/g,"0").replace(/[il]/g,"1").replace(/s/g,"5").replace(/b/g,"8");
const RX=/([^\s()\/]+?)\.(cr3|cr2|crw|arw|nef|nrw|raf|orf|rw2|pef|srw|dng|iiq|3fr|jpe?g|tiff?|psd|psb|heic)\b/i;
function find(t){const m=t.match(RX);if(!m)return null;const n=norm(m[1]);let hit=D.find(d=>d.n===n);
 if(!hit){const L=loose(n),c=D.filter(d=>loose(d.n)===L);if(c.length===1)hit=c[0]}
 if(!hit){for(const g of (m[1].match(/\d{3,}/g)||[]).sort((a,b)=>b.length-a.length)){const c=D.filter(d=>d.n.includes(g));if(c.length===1){hit=c[0];break}}}
 return hit||{f:m[1]+"."+m[2],none:1}}
const $=id=>document.getElementById(id);let last=null,lastTs=0;
const esc=s=>String(s).replace(/[&<>"]/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;"}[c]));
window.__live=o=>{if(!o)return;lastTs=o.ts||0;if(Date.now()-lastTs>6000){off();return}const t=o.t||"";if(t===last)return;last=t;
 if(t==="!sr"){$("live").classList.add("hide");mark(null);state("Mitlaufen braucht eine Erlaubnis: Systemeinstellungen → Datenschutz & Sicherheit → Bildschirm- & Systemaudioaufnahme → „Auswahl nach Bridge“ einschalten, danach die App neu starten.");return}
 if(t==="!ax"){$("live").classList.add("hide");mark(null);state("Mitlaufen braucht eine Erlaubnis: Systemeinstellungen → Datenschutz & Sicherheit → Bedienungshilfen → „Auswahl nach Bridge“ einschalten.");return}
 const d=find(t);if(!d){$("live").classList.add("hide");state("Mitlaufen ist an. Öffne ein Foto in Camera Raw, dann erscheint es hier.");mark(null);return}
 state("");$("live").classList.remove("hide");$("lname").textContent=d.f;
 if(d.none){$("limg").removeAttribute("src");$("lstars").innerHTML="";$("lpick").textContent="";$("lcom").innerHTML='<div class="lk" style="border-color:#555;color:#8e8e8e">Dieses Foto ist nicht in der Galerie.</div>';mark(null);return}
 $("limg").src=d.i;$("lstars").innerHTML="★".repeat(d.s)+"<i>"+"★".repeat(5-d.s)+"</i>";
 $("lpick").textContent=d.p?"♥ Vom Kunden ausgewählt":"Nicht ausgewählt";
 $("lcom").innerHTML=d.c?'<div class="lk">'+esc(d.c)+"</div>":'<div class="lk" style="border-color:#555;color:#8e8e8e">Kein Kommentar</div>';mark(d.n)};
function off(){if(last==="#off")return;last="#off";$("live").classList.add("hide");mark(null);state("Mitlaufen ist aus. Zum Einschalten die App „Auswahl nach Bridge“ öffnen → „Nur Kommentare mitlaufen“.")}
function state(s){$("lstate").textContent=s;$("lstate").classList.toggle("hide",!s)}
function mark(n){document.querySelectorAll(".c").forEach(c=>c.classList.toggle("cur",c.dataset.n===n))}
setInterval(()=>{const s=document.createElement("script");s.src=".kundenauswahl-live.js?"+Date.now();s.onload=s.onerror=()=>s.remove();document.head.append(s);if(lastTs&&Date.now()-lastTs>6000)off()},800);
</script></body></html>};
(my $safe = $title) =~ s{[/:\\]}{-}g;
my $out = $dir . encode('UTF-8', "/Kundenauswahl – $safe.html");
open(my $o, '>:utf8', $out) or die; print $o $html; close $o;
print "Geschrieben: ", scalar(@done), " Dateien, nicht gefunden: ", scalar(@missing), "\n", decode("UTF-8", $out), "\n";
exit 0 if $ENV{NO_DIALOG};

# ---- Bridge und Übersicht öffnen ----
# In der App zeigt „Kommentare mitlaufen“ die Übersicht im eigenen Fenster; sonst im Browser (im Hintergrund)
system('open', '-g', $out) unless $PF;
my ($bridge) = sort { $b cmp $a } glob('/Applications/Adobe\ Bridge*/Adobe\ Bridge*.app');
if ($bridge) { system('open', '-a', $bridge, $dir) } else { system('open', $dir) }
say_dialog(sprintf("Fertig: %d Fotos markiert (%d mit ♥ = Etikett „%s“, %d mit Kommentar).%s\n\nIn Bridge: Filter-Bedienfeld → Etikett „%s“ anklicken, dann siehst du nur die Auswahl. Kommentare stehen im Metadaten-Bedienfeld unter IPTC → Anweisungen und in der Übersicht.",
  scalar(@sel), $nPick, $LABEL, $nCom, (@missing ? "\n\nNicht gefunden: " . join(', ', @missing) : ''), $LABEL));
