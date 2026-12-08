# 03d — Contrato da API: formatos dos recursos

Parte de `03-contrato-api.md`. Notação estilo TypeScript; é a fonte para os tipos do app (`mobile/src/types/api.ts`) e para as `JsonResource` do backend.

Convenções desta página:
- `?` = campo pode faltar **somente** onde dito; no resto, todo campo listado está sempre presente (com `null` quando vazio). O app não precisa testar existência de chave.
- `Id = string` (ULID). `DateTime = string` (ISO-8601, `+00:00`, §1.11). `DateOnly = string` (`YYYY-MM-DD`).
- Enums de saída podem ganhar valores (§1.1).

```ts
// ---------- primitivos e envelopes ----------
type Id = string;
type DateTime = string;
type DateOnly = string;

interface GeoPoint { latitude: number; longitude: number }
interface ApproxPoint extends GeoPoint { precisionMeters: number } // 150 na v1

interface Resource<T> { data: T }

interface Paginated<T> {
  data: T[];
  meta: {
    currentPage: number; perPage: number; lastPage: number; total: number;
    from: number | null; to: number | null;
    center?: GeoPoint; radiusKm?: number; // só em GET /reports
  };
  links: { first: string; last: string; prev: string | null; next: string | null };
}

interface ApiError {
  message: string;                     // pt-BR, pronto para exibir
  code: ErrorCode;                     // catálogo em 03 §1.6
  errors?: Record<string, string[]>;   // só validation.failed / auth.invalid_credentials
  meta?: Record<string, unknown>;      // ex.: { reportId }, { retryAfter }, { attemptsLeft }
}

// ---------- enums ----------
type Species = 'dog' | 'cat';
type Size = 'small' | 'medium' | 'large';
type Sex = 'male' | 'female' | 'unknown';
type BreedStatus = 'known' | 'mixed' | 'unknown';
type AgeGroup = 'puppy' | 'adult' | 'senior' | 'unknown';
type ColorToken = 'black' | 'white' | 'brown' | 'caramel' | 'golden' | 'gray'
  | 'cream' | 'orange' | 'brindle' | 'spotted' | 'tricolor';
type ReportKind = 'lost' | 'found' | 'sighting';
type ReportStatus = 'lost' | 'found' | 'sighting' | 'resolved' | 'cancelled';
type Resolution = 'found_by_owner' | 'via_match' | 'returned_to_owner'
  | 'handed_to_shelter' | 'other';
type MatchStatus = 'pending' | 'notified' | 'confirmed' | 'dismissed';
type DismissReason = 'not_my_pet' | 'already_reunited' | 'other'          // pessoa
  | 'report_closed' | 'other_match_confirmed' | 'expired';                // sistema
type PhotoStatus = 'processing' | 'ready' | 'failed';
type NotificationType = 'match_found' | 'match_confirmed' | 'sighting_reported'
  | 'lost_pet_nearby' | 'lost_report_reminder';

// ---------- conta ----------
interface User {
  id: Id;
  name: string;
  email: string;            // só em GET/PATCH /me e AuthSession
  createdAt: DateTime;
}

interface AuthSession {
  user: User;
  token: { accessToken: string; tokenType: 'Bearer'; expiresAt: DateTime };
}

interface Device {
  id: Id;
  platform: 'ios' | 'android';
  appVersion: string | null;
  createdAt: DateTime;
  lastSeenAt: DateTime;
}                           // o expoPushToken nunca volta na resposta

// ---------- catálogos ----------
interface EnumOption<V extends string = string> { value: V; label: string }

interface Catalogs {
  species: EnumOption<Species>[];   sizes: EnumOption<Size>[];
  sexes: EnumOption<Sex>[];         breedStatuses: EnumOption<BreedStatus>[];
  ageGroups: EnumOption<AgeGroup>[]; colors: EnumOption<ColorToken>[];
  reportKinds: EnumOption<ReportKind>[]; reportStatuses: EnumOption<ReportStatus>[];
  resolutions: EnumOption<Resolution>[]; matchStatuses: EnumOption<MatchStatus>[];
  dismissReasons: EnumOption<DismissReason>[];
  notificationTypes: EnumOption<NotificationType>[];
  limits: {
    maxPhotos: number; maxPhotoBytes: number; maxRadiusKm: number;
    defaultRadiusKm: number; mapMaxPoints: number; perPageMax: number;
  };
}

interface Breed { id: Id; name: string; species: Species }

interface Characteristic {
  id: Id; key: string; label: string;
  category: string;          // ex.: 'accessory' | 'marking' | 'body' | 'behavior' (reconciliar com 02)
  species: Species[];
}

// ---------- atributos do animal ----------
interface AnimalAttributes {
  species: Species;
  breedStatus: BreedStatus;
  breed: Breed | null;
  size: Size | null;           // pet: sempre preenchido
  sex: Sex;
  colors: ColorToken[];        // 1..3
  colorNote: string | null;
  characteristics: Characteristic[];
}

// ---------- fotos ----------
interface Photo {
  id: Id;
  status: PhotoStatus;
  url: string | null;          // null enquanto processing/failed; 1600 px
  thumbnailUrl: string | null; // 400 px
  width: number | null;
  height: number | null;
  position: number;            // 0 = capa
}
type PetPhoto = Photo;
type ReportPhoto = Photo;

// ---------- pets (só o dono) ----------
interface Pet extends AnimalAttributes {
  id: Id;
  name: string;
  birthDate: DateOnly | null;
  birthDateEstimated: boolean;
  ageMonths: number | null;    // calculado de birthDate
  notes: string | null;
  photos: PetPhoto[];
  openReport: { id: Id; occurredAt: DateTime } | null; // registro lost aberto
  createdAt: DateTime;
  updatedAt: DateTime;
}

// ---------- registros ----------
interface ReportBase {
  id: Id;
  kind: ReportKind;
  status: ReportStatus;
  isOpen: boolean;                    // status ∈ lost|found|sighting
  resolution: Resolution | null;
  resolvedAt: DateTime | null;
  animal: AnimalAttributes & { ageGroup: AgeGroup };
  pet: { id: Id; name: string } | null; // só kind=lost (nome do pet é público)
  photos: ReportPhoto[];              // lost: fotos do pet; found/sighting: do registro
  occurredAt: DateTime;
  locationNote: string | null;
  description: string | null;
  circumstances: string | null;       // só lost
  sightingsCount: number;             // só lost; 0 nos demais
  isMine: boolean;
  createdAt: DateTime;
  updatedAt: DateTime;
  refreshedAt: DateTime | null;
}

// Visão de qualquer usuário autenticado que não é o dono (D10)
interface ReportPublic extends ReportBase {
  location: ApproxPoint;              // ponto público gravado (~150 m)
  distanceKm?: number;                // só em GET /reports (lista próxima)
}
// Sem: localização exata, contato, nome/e-mail do autor, estado do matching.

// Visão do dono
interface ReportOwner extends ReportBase {
  location: GeoPoint;                 // exata
  publicLocation: ApproxPoint;        // o que os outros veem (o app pode mostrar)
  matching: {
    status: 'queued' | 'running' | 'done' | 'failed';
    lastRunAt: DateTime | null;
  };
  matchCounts: { open: number; confirmed: number; dismissed: number };
  nextReminderAt: DateTime | null;    // só lost aberto
}

// Ponto do mapa (payload mínimo)
interface MapPoint {
  id: Id; kind: ReportKind; species: Species;
  location: GeoPoint;                 // ponto público
  occurredAt: DateTime;
  thumbnailUrl: string | null;
  isMine: boolean;
}
interface MapResponse {
  data: MapPoint[];
  meta: { count: number; limit: number; truncated: boolean };
}

// ---------- avistamentos de um lost ----------
interface Sighting {
  id: Id;
  reportId: Id;
  seenAt: DateTime;
  location: GeoPoint;                 // exata: só dono do lost e autor recebem este recurso
  note: string | null;
  photo: Photo | null;
  reporter: { displayName: string } | null; // só para o dono; null para o autor e conta excluída
  isMine: boolean;
  createdAt: DateTime;
}

// ---------- matches ----------
type Criterion = 'distance' | 'breed' | 'size' | 'sex' | 'color'
  | 'characteristics' | 'time';

interface CriterionScore {
  points: number;   // pode ser negativo (penalidade: raça diferente −10, sexo diferente −15)
  max: number;      // peso do critério (D6: 25, 15, 10, 10, 15, 15, 10)
  reason: string;   // pt-BR, ex.: "Mesmo porte (médio)"; distâncias arredondadas a 0,5 km
}

interface ScoreBreakdown {
  criteria: Record<Criterion, CriterionScore>;
  rawScore: number;            // soma dos points, limitada a [0, 100]
  quality: {
    multiplier: number;        // 0.7..1.0 (D6)
    filledFields: number;      // campos opcionais preenchidos nos dois lados
    totalFields: number;
  };
  algorithmVersion: string;    // ex.: "heuristic-v1" — score é heurística, não reconhecimento de imagem
}

interface MatchAction {
  actor: 'owner' | 'system';
  from: MatchStatus | null;
  to: MatchStatus;
  reason: string | null;
  createdAt: DateTime;
}

interface Match {
  id: Id;
  status: MatchStatus;
  score: number;               // inteiro 0..100 = round(rawScore × multiplier)
  scoreBreakdown: ScoreBreakdown;
  explanation: string;         // ex.: "Mesma espécie e porte; cor parecida (caramelo); visto a 1,5 km, 2 dias depois"
  distanceKm: number;          // ponto exato do lost × ponto público do candidato
  daysApart: number;           // candidate.occurredAt − lost.occurredAt, em dias (pode ser negativo até −3)
  perspective: 'lost_owner' | 'candidate_owner';
  lostReport: ReportPublic;
  candidateReport: ReportPublic;
  notifiedAt: DateTime | null;
  decidedAt: DateTime | null;
  dismissReason: DismissReason | null;
  actions?: MatchAction[];     // só em GET /matches/{id}
  createdAt: DateTime;
  updatedAt: DateTime;
}

// ---------- notificações ----------
type NotificationScreen = 'match' | 'report_matches' | 'report' | 'report_sightings';

interface Notification {
  id: Id;                      // UUID da tabela notifications do Laravel
  type: NotificationType;
  title: string;               // pt-BR
  body: string;                // pt-BR
  data: Record<string, string | number | null>; // por tipo, 03a
  target: { screen: NotificationScreen; params: Record<string, string> };
  readAt: DateTime | null;
  createdAt: DateTime;
}

// Push (Expo): { to, title, body, data: { notificationId, type, target, ...data } }

interface NotificationSettings {
  push: {
    matchFound: boolean; matchConfirmed: boolean; sightings: boolean;
    reminders: boolean; lostPetsNearby: boolean;
  };
  nearby: { enabled: boolean; radiusKm: number; homeLocation: GeoPoint | null };
  reminders: { enabled: boolean; days: number[] }; // days só leitura: config('reminders.days'), ex. [7,14,30]
  updatedAt: DateTime | null;
}
```

## Regras das Resources (backend)

- Uma `JsonResource` por formato acima; `ReportPublicResource` e `ReportOwnerResource` são **classes separadas** (não um `when()` dentro da mesma), para um teste de privacidade poder garantir as chaves da visão pública sem depender de condição.
- Datas via um helper único (`toIso8601String()` em UTC).
- `location` vem de `ST_Y`/`ST_X` por um scope de coordenadas (padrão reaproveitado do projeto antigo), nunca de colunas lat/lng.
- Relações sempre carregadas com `with()` na consulta (sem N+1); um teste conta consultas na lista próxima.
- `Notification.data` em camelCase (o antigo usava snake_case dentro de `data`).
