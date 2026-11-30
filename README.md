# QuickRecipe

Banyak orang, terutama yang memasak untuk diri sendiri, sering bingung menentukan menu dari bahan yang kebetulan ada di rumah. Bahan yang tidak terpantau akhirnya terbuang, sementara resep yang cocok sulit dicari satu per satu. QuickRecipe dibuat untuk membantu mengatasi hal itu: aplikasi Android yang mencatat isi kulkas, mencarikan resep dari bahan yang tersedia, lalu memandu proses memasak langkah demi langkah.

## Fitur

- **Akun**: daftar dengan nama, username, email, dan password, lalu masuk memakai email atau username. Lupa password dikirimi email reset. Ada dua peran: **user** masuk ke aplikasi utama, **admin** masuk ke halaman admin. Profil menyediakan edit nama, Sign Out, dan hapus akun beserta seluruh datanya.
- **Home, pencarian, kategori, detail resep**: baris Quick & Easy (maksimal 30 menit), Budget-friendly, Light meals (maksimal 400 Cal), dan Vegetarian mengikuti kategori yang dipilih. Pencarian mencakup nama resep dan nama bahan di semua kategori. Detail resep menampilkan tag dan alergen, mengatur jumlah porsi, dan memandu langkah memasak satu per satu.
- **Favorite**: simpan resep favorit per pengguna.
- **Fridge**: tambah, ubah, dan hapus bahan (nama, jumlah, satuan, kelompok, catatan), dengan filter per kelompok. Tombol **Use ingredients** memilih beberapa bahan dan mengurangi stok setelah konfirmasi. Stok nol tampil sebagai *Out of stock*.
- **Find recipes**: mencocokkan bahan yang stoknya lebih dari nol dengan resep, termasuk beberapa alias Indonesia/Inggris, dan menampilkan bahan yang tersedia dan yang kurang.
- **Koleksi**: kelompokkan resep ke folder bernama lewat ikon folder di Favorite/Fridge. Satu resep bisa masuk beberapa koleksi, dan menghapus koleksi tidak menghapus resep.
- **QuickRecipe AI**: tombol logo bulat yang bisa digeser membuka chat untuk mencari resep, memakai isi kulkas, info resep, bahan pengganti, daftar belanja, dan rencana menu. Riwayat chat tersimpan per akun dan bisa dihapus.

## Tim

| Nama | NIM |
|---|---|
| Edric Roland Li | 241401079 |
| Yasmin Assyifa | 241401076 |
| Najla Az Zahra Tanjung | 241401133 |

## Akun demo

| Peran | Username | Password |
|---|---|---|
| Admin | `admin` | `admin123` |
| User | `user` | `user123` |

Akun baru selalu berperan **user**. Peran admin diberikan lewat Firebase Console dengan mengubah field `role` menjadi `admin` pada dokumen `users/{uid}`.

## Menjalankan aplikasi

Membutuhkan Flutter (Dart ^3.13.2) dan Android SDK.

```powershell
flutter pub get
flutter run
```

Pilih perangkat Android dan pastikan terhubung ke internet (untuk Firebase dan gambar resep). Untuk membuat APK yang dibagikan ke penguji:

```powershell
flutter build apk --release
```

Hasil: `build/app/outputs/flutter-apk/app-release.apk`. APK debug jauh lebih lambat dan hanya untuk pengembangan.

Konfigurasi Firebase client (`quickrecipe-00`) sudah ada di `android/app/google-services.json` dan `lib/firebase_options.dart`. Jangan menambahkan password, token, atau service-account JSON ke repository.

## Struktur proyek

| Folder | Isi |
|---|---|
| `lib/screens` | Semua layar aplikasi, untuk user dan admin |
| `lib/widgets` | Komponen UI yang dipakai ulang |
| `lib/providers` | State aplikasi (Provider) |
| `lib/services` | Akses data Firestore: akun, resep, kulkas, koleksi, dan QuickRecipe AI |
| `lib/utils` | Konstanta warna |
| `test/` | Uji unit dan widget |
| `tools/intent` | Data, skrip latih, dan laporan evaluasi model intent QuickRecipe AI |
| `firestore.rules` | Aturan akses Firestore |

## Data (Cloud Firestore)

| Path | Isi |
|---|---|
| `Complete-Flutter-App/{recipeId}` | Katalog resep |
| `App-Category/{categoryId}` | Kategori: Breakfast, Lunch, Dinner, Snack, Dessert (+ All untuk filter) |
| `users/{uid}` | Nama, email, username, dan peran (`user` atau `admin`) |
| `usernames/{username}` | Penghubung username ke akun untuk login dengan username |
| `users/{uid}/favorites/{recipeId}` | Resep favorit |
| `users/{uid}/fridge/{itemId}` | Bahan di kulkas |
| `users/{uid}/stockOperations/{operationId}` | Penanda transaksi agar stok tidak berkurang dua kali |
| `users/{uid}/collections/{collectionId}` | Nama, catatan, dan daftar ID resep |
| `users/{uid}/aiChats/{chatId}` | Riwayat chat QuickRecipe AI |

Data pengguna hanya bisa diakses oleh UID pemiliknya, sedangkan katalog resep hanya bisa dibaca oleh pengguna yang sudah login (lihat `firestore.rules`). Foto resep bersumber dari [Wikimedia Commons](https://commons.wikimedia.org) dan [TheMealDB](https://www.themealdb.com/api.php); penulis dan lisensi tiap foto dicatat di field `imageAttribution`. Nilai kalori adalah perkiraan per porsi.

## Mengelola resep

Resep ditambah, diubah, dan dihapus oleh akun admin lewat dashboard (Manage recipes → Recipe List).

## Pengujian

```powershell
flutter test
python -m unittest discover -s tools/intent -p "test_*.py"
flutter analyze --no-fatal-infos
```
