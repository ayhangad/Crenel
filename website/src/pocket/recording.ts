// The 32-second sample recording of the Pocket app (its store captures use the same one) and the
// labels of the screens it appears on. The product page shows its features with this recording.
import type { Lang } from './pocket';

export const LINE = 5; // seconds between two lines
export const LENGTH = 32;

export const recording = {
  tr: {
    title: 'Sergi hazırlığı', speakers: ['Ada', 'Deniz'],
    lines: ['Fotoğraf sergisini hangi gün açıyoruz?', 'Cuma akşamı saat yedide. Avluda buluşalım.', 'Harika. Davetiyeleri bugün gönderirim.', 'Ben de yarın baskıları almaya giderim.', 'Kapakta hangi fotoğrafı kullanalım?', 'Vapurdan çektiğin İstanbul fotoğrafını çok sevdim.'],
    decision: 'Davetiye kapağında İstanbul fotoğrafı kullanılacak.', actions: ['Ada bugün davetiyeleri gönderecek.', 'Deniz yarın baskıları alacak.'],
    question: 'Baskıları kim alacak?', answer: 'Deniz yarın baskıları almaya gidecek.',
    library: { search: 'Kayıtlarda ara', folders: ['Toplantılar', 'Fikirler', 'Dersler'], items: [['Sergi hazırlığı', 'Bugün · 12:46', '00:32'], ['Alışveriş listesi', 'Bugün · 09:10', '00:14'], ['Haftalık değerlendirme', 'Dün · 17:25', '24:08']] },
    ui: { ready: 'Kayda hazır', recording: 'Kayıt sürüyor', paused: 'Duraklatıldı', live: 'Canlı transkript', auto: 'Otomatik', pause: 'Duraklat', resume: 'Devam et', finish: 'Bitir', start: 'Kaydı başlat', recent: 'Son kayıtlar', all: 'Tümü', today: 'Bugün', decisions: 'Kararlar', actions: 'Aksiyonlar', listen: 'Kaydı dinle' },
  },
  en: {
    title: 'Photography class', speakers: ['Maya', 'Alex'],
    lines: ['When does our class show open?', 'Friday at seven. Let’s meet in the courtyard.', 'Great. I’ll send the invitations today.', 'I’ll pick up the prints tomorrow.', 'Which photo should we use for the poster?', 'I like the one you took on the ferry.'],
    decision: 'Use the ferry photo for the poster.', actions: ['Maya will send the invitations today.', 'Alex will pick up the prints tomorrow.'],
    question: 'Who’s picking up the prints?', answer: 'Alex will pick them up tomorrow.',
    library: { search: 'Search recordings', folders: ['Meetings', 'Ideas', 'Classes'], items: [['Photography class', 'Today · 12:46', '00:32'], ['Shopping list', 'Today · 09:10', '00:14'], ['Weekly review', 'Yesterday · 17:25', '24:08']] },
    ui: { ready: 'Ready to record', recording: 'Recording', paused: 'Paused', live: 'Live transcript', auto: 'Auto', pause: 'Pause', resume: 'Resume', finish: 'Finish', start: 'Start recording', recent: 'Recent recordings', all: 'All', today: 'Today', decisions: 'Decisions', actions: 'Action items', listen: 'Play recording' },
  },
  de: {
    title: 'Teamrunde', speakers: ['Lena', 'Jonas'],
    lines: ['Wann eröffnen wir die Ausstellung?', 'Freitag um sieben. Wir treffen uns im Hof.', 'Gut. Ich verschicke die Einladungen heute.', 'Ich hole morgen die Abzüge ab.', 'Welches Bild nehmen wir fürs Plakat?', 'Das Foto vom Hafen gefällt mir am besten.'],
    decision: 'Das Hafenfoto kommt auf das Plakat.', actions: ['Lena verschickt heute die Einladungen.', 'Jonas holt morgen die Abzüge ab.'],
    question: 'Wer holt die Abzüge ab?', answer: 'Jonas holt sie morgen ab.',
    library: { search: 'Aufnahmen durchsuchen', folders: ['Meetings', 'Ideen', 'Kurse'], items: [['Teamrunde', 'Heute · 12:46', '00:32'], ['Einkaufsliste', 'Heute · 09:10', '00:14'], ['Wochenrückblick', 'Gestern · 17:25', '24:08']] },
    ui: { ready: 'Aufnahmebereit', recording: 'Aufnahme läuft', paused: 'Pausiert', live: 'Live-Transkript', auto: 'Automatisch', pause: 'Pause', resume: 'Fortsetzen', finish: 'Beenden', start: 'Aufnahme starten', recent: 'Letzte Aufnahmen', all: 'Alle', today: 'Heute', decisions: 'Beschlüsse', actions: 'Aufgaben', listen: 'Anhören' },
  },
} satisfies Record<Lang, unknown>;
export type Recording = (typeof recording)[Lang];

export const clock = (seconds: number) => `${String(Math.floor(seconds / 60)).padStart(2, '0')}:${String(Math.floor(seconds % 60)).padStart(2, '0')}`;

/** Each word with the moment it is spoken. */
export const spoken = (lines: string[]) => lines.map((line, i) => {
  const words = line.split(' ');
  const total = line.length;
  let passed = 0;
  return words.map((text) => {
    const at = i * LINE + .25 + (passed / total) * 4.1;
    passed += text.length + 1;
    return { text, at };
  });
});
