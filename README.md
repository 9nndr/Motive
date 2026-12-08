# Alight Motion XML Intelligence

Dokumentasi awal untuk aplikasi mobile Android/iOS yang memahami, memodifikasi, dan menghasilkan project Alight Motion berdasarkan struktur yang sudah diverifikasi.

## Dokumen
- `PRD.md` — tujuan produk, ruang lingkup, fitur, dan kriteria penerimaan.
- `AGENTS.md` — instruksi kerja untuk coding agent.
- `docs/ARCHITECTURE.md` — rancangan teknis Flutter, Rust, SQLite, dan local intelligence.
- `docs/REVERSE_ENGINEERING_PLAN.md` — rencana eksperimen black-box menggunakan project hasil ekspor.
- `docs/KNOWLEDGE_BASE_SCHEMA.md` — format metadata pengetahuan efek dan preset.
- `docs/ROADMAP.md` — tahapan pengembangan.
- `docs/DECISIONS.md` — keputusan dan pertanyaan terbuka.

## Prinsip
1. Local-first: tidak ada API LLM eksternal pada MVP.
2. XML-first: fokus pada struktur project Alight Motion.
3. Evidence-driven: jangan mengarang tag, atribut, ID efek, atau parameter.
4. Safe editing: file sumber tidak pernah ditimpa secara default.
5. Mulai dari parser dan rule engine; LLM lokal hanya opsional setelah fondasi stabil.

Dokumen ini bukan spesifikasi resmi format Alight Motion. Format harus ditemukan dan divalidasi melalui sampel project yang dibuat dan diekspor dari aplikasi.
