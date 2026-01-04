# 📐 Design Brief: PhotoShare

## Projektübersicht

**PhotoShare** ist eine privacy-fokussierte Foto-Sharing-App. Nutzer können Alben erstellen und mit Freunden und Familie teilen – ganz ohne Account-Erstellung. Die App ist als Web-Anwendung konzipiert und muss auf Desktop und Mobile gleichermaßen funktionieren.

**Domain:** fototausch.eu  
**Tech Stack:** Phoenix LiveView, Tailwind CSS

---

## 📱 Seiten & UI-Komponenten

### 1. Homepage (Album erstellen)
**Route:** `/`

#### Layout
- Zentriertes Karten-Layout
- Decorative Blob-Elemente im Hintergrund
- Burger-Menü oben rechts

#### Komponenten

| Element | Beschreibung | States |
|---------|--------------|--------|
| **Logo-Icon** | Gradient-Box mit Foto-Icon | - |
| **Titel** | "PhotoShare" mit Gradient-Text für "Share" | - |
| **Untertitel** | "Share photos with friends & family. No account needed." | - |
| **Album-Name Input** | Textfeld mit Placeholder "e.g. silvester-2025" | Focus, Hover |
| **Zufallsname-Button** | 🔄 Icon-Button neben Input | Hover, Click |
| **Passwort Input** | Optional, Password-Typ | Focus, Hover |
| **Create Album Button** | Primärer CTA mit Gradient | Hover, Loading (mit Spinner), Disabled |
| **Feature-Cards** | 4 kleine Cards mit Emoji + Text | - |
| **Footer-Text** | "No tracking. No accounts. Just share." | - |

#### Feature-Cards (Grid 2x2)
1. 📱 "Works on any device"
2. 🔒 "Optional password"
3. 👥 "Everyone can upload"
4. 📦 "Download as ZIP"

---

### 2. Album-Ansicht
**Route:** `/album/:slug`

#### Header (Sticky)
| Element | Beschreibung | States |
|---------|--------------|--------|
| **Home-Link** | Foto-Icon, führt zur Startseite | Hover |
| **Album-Name** | Formatiert aus Slug (z.B. "Silvester 2025") | - |
| **Copy Link Button** | Link-Icon | Hover, Click (Toast) |
| **Notification Bell** | Push-Benachrichtigungen abonnieren | Subscribed (grüner Check-Badge), Unsubscribed |
| **Stats** | Anzahl Fotos, Gesamtgröße (nur Desktop) | - |
| **Burger-Menü** | Navigation | Open/Closed |

#### Filter & Sortierung
| Element | Beschreibung | States |
|---------|--------------|--------|
| **Uploader-Filter** | Pills mit farbigen Dots + Name | Active (ring), Inactive |
| **"All" Filter** | Standard-Filter für alle Fotos | Active/Inactive |
| **Sort-Buttons** | "Upload Date", "Taken", "Name" | Active (bg-purple-500), Inactive |
| **Sort-Direction Toggle** | Auf-/Absteigend Icon | Ascending, Descending |

#### Photo Grid
| Element | Beschreibung | States |
|---------|--------------|--------|
| **Photo Card** | Quadratisch, Thumbnail | Hover (scale, ring) |
| **Uploader-Badge** | Farbiger Dot + Name (Name nur bei Hover) | Hover: Name erscheint |
| **Empty State** | "No photos yet" mit Upload-Button | - |
| **Filter Empty State** | "No photos match the current filter" + Clear-Button | - |

#### Floating Action Buttons (FABs)
| Element | Beschreibung | States |
|---------|--------------|--------|
| **Download FAB** | Erscheint nur wenn Fotos vorhanden | Hover |
| **Upload FAB** | Immer sichtbar, Gradient-Hintergrund | Hover (scale), Click |

---

### 3. Upload-Flow

#### 3.1 Quality Reminder Modal (vor Upload)
| Element | Beschreibung |
|---------|--------------|
| **Icon** | 📸 in Gradient-Box |
| **Titel** | "Upload Best Quality" |
| **Checkliste** | 3 Punkte mit ✓ Icon |
| **Name Input** | Optional, "Your name" |
| **Remember Checkbox** | "I understand, don't show this again" (nur wenn Name eingegeben) |
| **Cancel/Continue Buttons** | Secondary + Primary |

#### 3.2 Upload Modal
| Element | Beschreibung | States |
|---------|--------------|--------|
| **Drag & Drop Zone** | Mit gestricheltem Border | Hover/Dragover (border-purple) |
| **Browse Files Button** | Hidden File Input mit sichtbarem Button | - |
| **Supported Formats** | "JPEG, PNG, GIF, WebP, HEIC • Max 200MB per file" | - |
| **Upload Entry List** | Scrollbar, max-height | - |
| **Entry Row** | Icon, Filename, Progress-Bar, Cancel-Button | Valid, Invalid (rot) |
| **Error Messages** | "File too large", "Invalid file type" etc. | - |
| **Upload Button** | "Upload X Photo(s)" | Enabled/Disabled |

---

### 4. Download Modal

| Element | Beschreibung |
|---------|--------------|
| **Download Option: All photos** | Icon + "X photos • Size" |
| **Download Option: Others' photos** | "Excludes your uploads" |
| **Download Option: My photos** | "Only your uploads" |
| **iOS Instructions Box** | 📱 Amber-colored Hinweis für iPhone-Nutzer |

---

### 5. Lightbox

| Element | Beschreibung | States |
|---------|--------------|--------|
| **Hintergrund** | Schwarz 95% Opacity | - |
| **Close Button** | X-Icon oben rechts | Hover |
| **Navigation Buttons** | Pfeil links/rechts (nur wenn > 1 Foto) | Hover |
| **Foto-Container** | Progressive Loading (Blurred Thumb → Preview) | Loading, Loaded |
| **Info-Bar (Bottom)** | Uploader-Badge, Filename, Download-Button | Gradient-Overlay |
| **Keyboard Navigation** | Escape zum Schließen | - |

---

### 6. Passwort-Eingabe (Protected Albums)
**Route:** `/album/:slug/auth`

| Element | Beschreibung | States |
|---------|--------------|--------|
| **Lock-Icon** | Gradient-Box mit Schloss | - |
| **Titel** | "Protected Album" | - |
| **Untertitel** | "Enter the password to view this album" | - |
| **Password Input** | Mit Error-Styling bei falschem Passwort | Normal, Error |
| **Error Message** | Rot, unter Input | - |
| **Unlock Button** | Gradient, volle Breite | Hover |
| **Back Link** | "← Back to home" | Hover |

---

### 7. Admin Login
**Route:** `/admin/login`

| Element | Beschreibung | States |
|---------|--------------|--------|
| **Shield-Icon** | Rot-Orange Gradient | - |
| **Titel** | "Admin Access" | - |
| **Password Input** | Analog zu Album-Auth | Normal, Error |
| **Login Button** | Rot-Orange Gradient | Hover |
| **Back Link** | "← Back to home" | Hover |

---

### 8. Admin Panel
**Route:** `/admin`

#### Header
| Element | Beschreibung |
|---------|--------------|
| **Titel** | "Album Management" |
| **Logout Button** | Text-Button |
| **Burger-Menü** | Navigation |

#### Storage Box Status Card
| Element | Beschreibung | States |
|---------|--------------|--------|
| **Storage Mode Label** | "Local Only", "Hybrid", "Remote Only" | - |
| **Connection Status** | Mit animiertem Dot | Connected (grün), Disconnected (rot), Checking (amber), Disabled |
| **Synced Count** | Zahl in Emerald | - |
| **Pending Sync Count** | Zahl in Amber | - |
| **Sync Progress Bar** | Gradient Emerald-Teal | 0-100% |
| **Sync All Button** | Nur bei unsynced > 0 | - |
| **Refresh Button** | Spinner-Animation beim Laden | Loading, Normal |

#### Tabs
| Element | Beschreibung | States |
|---------|--------------|--------|
| **Albums Tab** | "Albums (X)" | Active, Inactive |
| **Files Tab** | "Files (X)" | Active, Inactive |

#### Stats Cards (Grid 3x1)
1. **Total Albums** - Indigo
2. **Total Photos** - Violet
3. **Storage Used** - Fuchsia

#### Albums List (Tab: Albums)
| Element | Beschreibung | States |
|---------|--------------|--------|
| **Album Row** | Icon + Slug + Protected Badge + Stats | Hover (Buttons erscheinen) |
| **Stats** | "X photos • Size • Time ago" | - |
| **Protected Badge** | "🔒 Protected" in Amber | - |
| **Copy Link Button** | Hover-only sichtbar | - |
| **Open in New Tab Button** | Hover-only sichtbar | - |
| **Delete Button** | Hover-only sichtbar, rot bei Hover | - |
| **Delete Confirmation** | Inline-Ersatz für Row | Cancel + Delete Buttons |
| **Empty State** | "No albums yet" + Create Button | - |

#### Files Table (Tab: Files)
| Element | Beschreibung | States |
|---------|--------------|--------|
| **Thumbnail** | 40x40 px | - |
| **Filename** | Truncated + UUID Prefix | - |
| **Album Link** | Klickbar, Indigo | Hover |
| **File Size** | Formatiert | - |
| **Sync Status Badge** | "Synced" (grün), "Remote" (blau), "Local" (amber), "Pending" (grau) | - |
| **Synced At** | Relative Zeit | - |
| **Delete Button** | Mit Confirmation | Normal, Confirmation |

---

### 9. Burger-Menü (Global Component)

| Element | Beschreibung | States |
|---------|--------------|--------|
| **Burger Button** | 3-Linien Icon | Closed |
| **Close Button** | X Icon | Open |
| **Dropdown** | Glasmorphism-Container | Hidden, Visible |
| **Menu Items** | "Create Album", "Album Management" | Active (current page), Inactive |

---

## 🔔 Benachrichtigungen & Feedback

### Flash Messages
| Typ | Styling |
|-----|---------|
| **Success/Info** | Emerald-Background, weißer Text |
| **Error** | Red-Background, weißer Text |

Position: Fixed top-right, auto-dismiss bei Click

### Toast-Nachrichten (nach Aktionen)
- "Link copied to clipboard!"
- "X photo(s) uploaded successfully!"
- "Album created!"
- "You'll be notified when new photos are added!"
- "Notifications disabled"

---

## 📊 Uploader-Farben

Jeder Uploader bekommt automatisch eine einzigartige Farbe zugewiesen:
- Die Farbe wird als Dot neben dem Namen angezeigt
- Farben sollten sich gut vom dunklen Hintergrund abheben
- Farben werden konsistent für denselben Uploader verwendet

---

## 📱 Responsive Design Hinweise

### Mobile-spezifisch
- Header-Stats ausgeblendet (nur Desktop)
- Touch-Targets mindestens 44x44px
- Swipe-Gesten im Lightbox
- Upload-Modal: Kein Drag & Drop, File-Picker prominenter
- Grid: 2 Spalten statt 5 auf Mobile

### Breakpoints (Tailwind)
- `sm:` ≥640px
- `md:` ≥768px
- `lg:` ≥1024px

---

## 🎭 Animationen & Micro-Interactions

1. **Blob-Animationen** (Hintergrund): Langsam bewegende, farbige Kreise
2. **Button Hover/Press**: `scale-[1.02]` / `scale-[0.98]`
3. **Photo Hover**: `scale-105`, `ring-2 ring-purple-500`
4. **Uploader Name Reveal**: `max-w-0` → `max-w-[80px]` bei Hover
5. **Progress Bars**: Transition-Animationen
6. **Loading Spinner**: Rotate-Animation (`animate-spin`)
7. **Lightbox Image Transition**: Blur → Sharp (opacity transition)

---

## 📋 Zusammenfassung der Haupt-Screens

1. **Homepage** - Album erstellen
2. **Album View** - Fotos ansehen, hochladen, herunterladen
3. **Quality Reminder Modal** - Vor dem Upload
4. **Upload Modal** - Drag & Drop / File Picker
5. **Download Modal** - Download-Optionen
6. **Lightbox** - Vollbild-Fotoansicht
7. **Album Auth** - Passwort-Eingabe für geschützte Alben
8. **Admin Login** - Admin-Zugang
9. **Admin Panel** - Alben & Dateien verwalten

---

## ✅ Wichtige UX-Prinzipien

1. **Kein Account erforderlich** - Alles funktioniert ohne Registrierung
2. **Progressive Disclosure** - Optionale Features versteckt (Passwort, Name)
3. **Sofortiges Feedback** - Toast-Nachrichten, Progress-Bars
4. **Mobile First** - Große Touch-Targets, responsive Layouts
5. **Privacy by Design** - Kein Tracking, keine Third-Party Scripts
6. **Schnelle Ladezeiten** - Lazy Loading, optimierte Previews

---

## 🖼️ Icon-Verwendung

Die App verwendet **Heroicons** (Outline-Stil, stroke-width 1.5):
- Foto-Icon (Album)
- Link-Icon (Teilen)
- Bell-Icon (Benachrichtigungen)
- Plus-Icon (Upload/Erstellen)
- Download-Icon
- X-Icon (Schließen)
- Pfeil-Icons (Navigation)
- Lock-Icon (Passwort)
- Gear-Icon (Admin)
- Trash-Icon (Löschen)
- Refresh-Icon (Aktualisieren)

---

**Fragen an den Designer:**
1. Soll das aktuelle Purple-Pink Farbschema beibehalten werden?
2. Gibt es Wünsche für einen Light-Mode?
3. Sollen spezielle Animationen oder Illustrationen ergänzt werden?
4. Gibt es Brand-Guidelines, die beachtet werden müssen?

