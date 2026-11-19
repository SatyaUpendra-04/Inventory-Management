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

export type AssetBrief = {
  id: string;
  tag: string;
  type: string;
  typeCode: string;
  category: string;
  meters: string[];
  serial: string | null;
  serviceability: Serviceability;
  custody: Custody;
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
  flights: {
    id: string; flownOn: string; hours: number; landings: number; images: number; void: boolean;
    voidReason: string; drone: string; pilot: string;
  }[];
  sessions: {
    id: string; surveyedOn: string; hours: number; mode: string; areaHa: number | null; points: number;
    fixRate: number | null; void: boolean; voidReason: string; surveyor: string;
  }[];
};

export type Store = { id: string; label: string; gcpOnHand?: number };

export type CheckoutOptions = {
  today: string;
  kits: { id: string; code: string; name: string; members: string[] | null }[];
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
};
