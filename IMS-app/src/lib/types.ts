/** The shapes the IMS API functions return (see supabase/migrations/*_api.sql). */

export type Role = 'admin' | 'pilot' | 'surveyor';
export type Serviceability = 'serviceable' | 'limited' | 'unserviceable' | 'retired';
export type Custody = 'in_store' | 'reserved' | 'deployed' | 'in_maintenance' | 'in_transit' | 'disposed';
export type ProjectStatus = 'planned' | 'active' | 'completed' | 'cancelled';

export type Me = {
  id: string;
  username: string;
  fullName: string;
  role: Role;
  email: string;
  phone: string;
  employeeId: string;
  today: string;
  licence: { number: string; expiresOn: string; status: 'valid' | 'expiring' | 'expired' } | null;
  permissions: string[];
};

export type ProjectSummary = {
  id: string;
  code: string;
  name: string;
  status: ProjectStatus;
  site: string;
  startsOn: string;
  endsOn: string | null;
  roles: string[];
  myFlights: number;
  myFlightHours: number;
  mySessions: number;
  mySurveyHours: number;
  openDeployments: number;
};

/** The category tile an item sits under in the check-out shop (same keys as the desktop). */
export type Tile = 'kits' | 'drone' | 'battery' | 'gnss' | 'field';
export type LookTone = 'success' | 'warning' | 'danger' | 'neutral';

export type AssetBrief = {
  id: string;
  tag: string;
  type: string;
  typeCode: string;
  typeId?: string;
  category: string;
  tile?: Exclude<Tile, 'kits'>;
  meters: string[];
  serial: string | null;
  make?: string | null;
  model?: string | null;
  isComponent?: boolean;
  serviceability: Serviceability;
  custody: Custody;
  kitId?: string | null;
  kitCode?: string | null;
  /** The one thing worth knowing at a glance, coloured by tone (desktop: looks.py). */
  tone?: LookTone;
  note?: string;
};

/** A kit as a card in the check-out shop (desktop: cart.py kit_card). */
export type KitCard = {
  id: string;
  code: string;
  name: string;
  icon: 'drone' | 'satellite' | 'layers';
  tone: LookTone;
  note: string;
  packed: number;
  wanted: number;
  memberIds: string[];
  members: string[];
  summary: string;
};

export type Person = {
  id: string;
  name: string;
  role: Role;
  licenceValid: boolean;
  licenceExpiresOn: string | null;
};

export type DeploymentSummary = {
  id: string;
  version: number;
  state: 'pending' | 'out' | 'returned' | 'cancelled';
  deployedOn: string;
  returnedOn: string | null;
  gcpQuantity: number;
  items: AssetBrief[];
  crew: string[];
};

export type ProjectDetail = {
  id: string;
  version: number;
  code: string;
  name: string;
  client: string;
  status: ProjectStatus;
  startsOn: string;
  endsOn: string | null;
  site: string;
  chiefPilot: string | null;
  leadSurveyor: string | null;
  isOpen: boolean;
  canCheckOut: boolean;
  canLog: boolean;
  totals: { flights: number; flightHours: number; sessions: number; surveyHours: number; gcpIssued: number; gcpUsed: number };
  deployments: DeploymentSummary[];
  flights: ProjectFlight[];
  sessions: {
    id: string; surveyedOn: string; hours: number; mode: string; areaHa: number | null; points: number;
    fixRate: number | null; void: boolean; voidReason: string; surveyor: string;
  }[];
};

/** One flight on a project (numbered per project; see lib/flights.ts). */
export type ProjectFlight = {
  id: string; flightNo: number; mission: string; flownOn: string;
  tookOffAt: string | null; landedAt: string | null; hours: number; landings: number; images: number;
  void: boolean; voidReason: string; drone: string; pilot: string;
  deploymentId: string; droneId: string; pilotId: string;
  batteryIds: string[] | null; mediaIds: string[] | null; ppkBaseId: string | null; batteries: string[] | null;
};

export type Store = { id: string; label: string; gcpOnHand?: number };

export type CheckoutOptions = {
  today: string;
  kits: KitCard[];
  equipment: AssetBrief[];
  crew: Person[];
  stores: Store[];
  canIssueGcp: boolean;
};

export type Readiness = {
  blockers: string[];
  warnings: string[];
  assetIds: string[];
  gcpAvailable: number;
  ready: boolean;
};

export type DeploymentDetail = {
  id: string;
  version: number;
  state: DeploymentSummary['state'];
  projectId: string;
  project: string;
  deployedOn: string;
  returnedOn: string | null;
  today: string;
  gcpQuantity: number;
  gcpSiteId: string | null;
  items: AssetBrief[];
  crew: Person[];
  stores: Store[];
  canReturn: boolean;
  canLog: boolean;
};

export type ReturnCondition = 'ok' | 'limited' | 'grounded';
export type ReturnLine = { assetId: string; condition: ReturnCondition; note: string };

export type BatteryState = {
  cycles: number;
  cycleLimit: number | null;
  health: number | null;
  healthMeasured: boolean;
  condition: 'ok' | 'storage_due' | 'near_limit' | 'retire' | 'unsafe';
  reasons: string[];
  warnings: string[];
  idleDays: number | null;
  lastCheck: string | null;
};

export type AssetDetail = {
  id: string;
  tag: string;
  type: string;
  category: string;
  serial: string | null;
  make: string | null;
  model: string | null;
  homeSite: string | null;
  serviceability: Serviceability;
  custody: Custody;
  project: string | null;
  meters: Record<string, number> | null;
  groundingReasons: string[];
  documents: { severity: 'danger' | 'warning'; message: string }[];
  maintenance: { name: string; state: 'due_soon' | 'due' | 'overdue'; summary: string; lifeLimit: boolean }[];
  defects: {
    number: string; state: string; description: string; foundOn: string; limitation: string;
    deferredUntil: string | null;
  }[];
  battery: BatteryState | null;
  fittedParts: AssetBrief[];
  canReportDefect: boolean;
  canRecordCheck: boolean;
  // the passport (migration 8); absent on a server that has not run it yet
  tile?: Exclude<Tile, 'kits'>;
  look?: { tone: LookTone; note: string };
  headline?: { tone: LookTone | 'info'; text: string };
  nextCheck?: { name: string; used: number; every: number; unit: string } | null;
  kit?: { id: string; code: string; name: string } | null;
  deployment?: { id: string; deployedOn: string; project: string | null } | null;
  isDrone?: boolean;
  canReturn?: boolean;
  canLog?: boolean;
  canCheckOut?: boolean;
};

// ---------------------------------------------------------------- migration 9

export type Month = { month: string; label: string };

/** Everything known about one item (asset_history). */
export type AssetHistory = {
  id: string;
  meters: string[];
  acquiredOn: string | null;
  totals: {
    hours: number; cycles: number; landings: number; flights: number; surveys: number;
    projects: number; daysOut: number; defects: number; ageDays: number | null;
  };
  usage: (Month & { hours: number; cycles: number; landings: number })[];
  projects: {
    id: string; code: string; name: string; status: ProjectStatus; site: string;
    from: string; to: string; out: boolean; hours: number; jobs: number;
  }[];
  work: {
    kind: 'flight' | 'survey'; id: string; label: string; on: string; hours: number; person: string | null;
    part: string; detail: string; void: boolean; project: string | null;
  }[];
  people: { name: string; hours: number; jobs: number }[];
  completions: { task: string; on: string; by: string | null; notes: string; workOrder: string | null }[];
  workOrders: {
    number: string; title: string; state: string; openedOn: string; closedOn: string | null; workDone: string; parts: string;
  }[];
  defects: {
    number: string; state: string; description: string; foundOn: string; by: string | null; note: string; limitation: string;
  }[];
  batteryChecks: {
    on: string; health: number | null; resistance: number | null; imbalance: number | null;
    swelling: boolean; damage: boolean; by: string | null; notes: string;
  }[];
  calibrations: {
    kind: string; on: string; result: 'pass' | 'adjusted' | 'fail'; horizontalMm: number | null;
    verticalMm: number | null; validUntil: string | null; reference: string;
  }[];
  firmware: { version: string; on: string; note: string }[];
  papers: { kind: string; reference: string; issuer: string; validUntil: string | null; state: 'ok' | 'expiring' | 'expired' }[];
  timeline: {
    on: string; icon: 'out' | 'back' | 'status' | 'move' | 'wrench' | 'defect' | 'battery' | 'target' | 'chip' | 'part';
    tone: 'success' | 'warning' | 'danger' | 'info' | 'neutral'; title: string; detail: string; by: string | null;
  }[];
};

export type LicenceState = 'none' | 'valid' | 'expiring' | 'expired';

export type PeopleOverview = {
  people: {
    id: string; name: string; role: Role; employeeId: string; phone: string; email: string; active: boolean;
    licence: LicenceState; licenceExpiresOn: string | null; outOn: string | null; projects: string[];
    hours30: number; jobs30: number; lastWorked: string | null;
  }[];
  projects: {
    id: string; code: string; name: string; status: ProjectStatus; site: string; startsOn: string;
    endsOn: string | null; out: boolean; people: { id: string; name: string; role: string }[];
  }[];
  counts: { people: number; inField: number; licenceIssues: number };
};

export type PersonDetail = {
  id: string; name: string; role: Role; employeeId: string; email: string; phone: string; active: boolean;
  licence: { number: string | null; expiresOn: string | null; state: LicenceState; daysLeft: number | null };
  totals: {
    flights: number; flightHours: number; surveys: number; surveyHours: number; images: number;
    projects: number; defectsReported: number;
  };
  monthly: (Month & { flightHours: number; surveyHours: number })[];
  projects: {
    id: string; code: string; name: string; status: ProjectStatus; roles: string[]; startsOn: string;
    endsOn: string | null; flights: number; hours: number;
  }[];
  recent: {
    kind: 'flight' | 'survey'; label: string; on: string; hours: number; mission: string; project: string | null;
    equipment: string | null; equipmentId: string | null;
  }[];
  equipmentOut: { deploymentId: string; project: string | null; since: string; count: number; tags: string[] }[];
  drones: { tag: string; id: string; hours: number }[];
  defects: { number: string; tag: string; assetId: string; state: string; foundOn: string; description: string }[];
};

export type AlertKind = 'defect' | 'battery' | 'return' | 'grounded' | 'maintenance' | 'papers' | 'licence' | 'overdue';

export type Alerts = {
  items: {
    kind: AlertKind; tone: 'success' | 'warning' | 'danger' | 'info' | 'neutral'; title: string; detail: string;
    on: string | null; by?: string | null; state?: string; assetId?: string; tag?: string; userId?: string; projectId?: string;
  }[];
  counts: { danger: number; warning: number; other: number };
};

export type FleetSummary = {
  total: number; ready: number; out: number; grounded: number; maintenance: number;
  tiles: { tile: Exclude<Tile, 'kits'>; total: number; ready: number; out: number; grounded: number }[];
  days: { day: string; label: string; flights: number; hours: number }[];
  month: { flights: number; hours: number; surveys: number; images: number };
  projects: { active: number; planned: number };
};
