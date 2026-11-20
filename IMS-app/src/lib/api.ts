/**
 * The IMS API: one typed function per database function. The database checks everything
 * again; nothing here is trusted for security. Errors become plain sentences.
 */
import { randomUUID } from 'expo-crypto';

import { supabase } from './supabase';
import type {
  Alerts,
  AssetHistory,
  FleetSummary,
  PeopleOverview,
  PersonDetail,
  AssetDetail,
  CheckoutOptions,
  DeploymentDetail,
  Me,
  ProjectDetail,
  ProjectSummary,
  Readiness,
  ReturnLine,
} from './types';

export type ErrorKind = 'rule' | 'notFound' | 'forbidden' | 'conflict' | 'signedOut' | 'offline' | 'unknown';

export class ApiError extends Error {
  constructor(
    message: string,
    readonly kind: ErrorKind,
  ) {
    super(message);
    this.name = 'ApiError';
  }
}

const KINDS: Record<string, ErrorKind> = {
  IMS01: 'rule',
  IMS02: 'notFound',
  IMS03: 'forbidden',
  IMS04: 'conflict',
  IMS05: 'signedOut',
};

/** Turns any failure into a message a person can act on, without leaking internals. */
export function toApiError(error: unknown): ApiError {
  if (error instanceof ApiError) return error;
  const e = (error ?? {}) as { code?: string; message?: string };
  const message = typeof e.message === 'string' ? e.message : '';
  const kind = e.code ? KINDS[e.code] : undefined;
  if (kind) return new ApiError(message, kind);
  if (e.code === '42501') return new ApiError('You do not have permission to do this.', 'forbidden');
  if (e.code === 'PGRST301' || e.code === 'PGRST303' || /jwt expired/i.test(message)) {
    return new ApiError('Please sign in again.', 'signedOut');
  }
  if (/network request failed|failed to fetch|network error|timeout/i.test(message)) {
    return new ApiError('No connection. Check your signal and try again.', 'offline');
  }
  return new ApiError('Something went wrong. Please try again.', 'unknown');
}

async function call<T>(fn: string, args?: Record<string, unknown>): Promise<T> {
  try {
    const { data, error } = await supabase().rpc(fn, args);
    if (error) throw error;
    return data as T;
  } catch (e) {
    throw toApiError(e);
  }
}

/** A new id for one action. Reuse it when retrying the same action: it then runs once. */
export function newCommandId(): string {
  return randomUUID();
}

// ---------------------------------------------------------------- reads

export const api = {
  me: () => call<Me>('me'),
  myProjects: () => call<ProjectSummary[]>('my_projects'),
  project: (id: string) => call<ProjectDetail>('project_detail', { p_project_id: id }),
  checkoutOptions: (projectId: string) => call<CheckoutOptions>('checkout_options', { p_project_id: projectId }),
  readiness: (a: CheckoutRequest) =>
    call<Readiness>('checkout_readiness', {
      p_project_id: a.projectId,
      p_asset_ids: a.assetIds,
      p_kit_ids: a.kitIds,
      p_crew_ids: a.crewIds,
      p_gcp_quantity: a.gcpQuantity,
      p_gcp_site_id: a.gcpSiteId,
      p_deployed_on: a.deployedOn,
    }),
  deployment: (id: string) => call<DeploymentDetail>('deployment_detail', { p_deployment_id: id }),
  assetById: (id: string) => call<AssetDetail>('asset_detail', { p_asset_id: id }),
  assetByLabel: (code: string) => call<AssetDetail>('asset_detail', { p_code: code }),
  assetHistory: (id: string) => call<AssetHistory>('asset_history', { p_asset_id: id }),
  people: () => call<PeopleOverview>('people_overview'),
  person: (id: string) => call<PersonDetail>('person_detail', { p_user_id: id }),
  alerts: () => call<Alerts>('alerts'),
  fleet: () => call<FleetSummary>('fleet_summary'),

  // ------------------------------------------------------------- actions (each with a command id)

  checkOut: (commandId: string, a: CheckoutRequest & { notes: string }) =>
    call<{ deploymentId: string; warnings: string[] }>('check_out', {
      p_command_id: commandId,
      p_project_id: a.projectId,
      p_asset_ids: a.assetIds,
      p_kit_ids: a.kitIds,
      p_crew_ids: a.crewIds,
      p_gcp_quantity: a.gcpQuantity,
      p_gcp_site_id: a.gcpSiteId,
      p_deployed_on: a.deployedOn,
      p_notes: a.notes,
    }),
  returnDeployment: (
    commandId: string,
    a: { deploymentId: string; version: number; lines: ReturnLine[]; gcpReturned: number; returnSiteId: string | null; returnedOn: string },
  ) =>
    call<{ deploymentId: string }>('return_deployment', {
      p_command_id: commandId,
      p_deployment_id: a.deploymentId,
      p_expected_version: a.version,
      p_lines: a.lines,
      p_gcp_returned: a.gcpReturned,
      p_return_site_id: a.returnSiteId,
      p_returned_on: a.returnedOn,
    }),
  logFlight: (commandId: string, a: FlightRequest) =>
    call<{ sortieId: string; flightNo: number }>('log_flight', {
      p_command_id: commandId,
      p_deployment_id: a.deploymentId,
      p_drone_id: a.droneId,
      p_pilot_id: a.pilotId,
      p_flown_on: a.flownOn,
      p_hours: a.hours,
      p_landings: a.landings,
      p_cycles: a.cycles,
      p_images: a.images,
      p_battery_ids: a.batteryIds,
      p_media_ids: a.mediaIds,
      p_ppk_base_id: a.ppkBaseId,
      p_notes: a.notes,
      p_mission: a.mission,
      p_took_off_at: a.tookOffAt,
      p_landed_at: a.landedAt,
    }),
  logSurvey: (commandId: string, a: SurveyRequest) =>
    call<{ sessionId: string }>('log_survey', {
      p_command_id: commandId,
      p_deployment_id: a.deploymentId,
      p_surveyor_id: a.surveyorId,
      p_surveyed_on: a.surveyedOn,
      p_hours: a.hours,
      p_mode: a.mode,
      p_base_id: a.baseId,
      p_rover_ids: a.roverIds,
      p_controller_id: a.controllerId,
      p_battery_ids: a.batteryIds,
      p_area_ha: a.areaHa,
      p_points: a.points,
      p_fix_rate: a.fixRate,
      p_notes: a.notes,
    }),
  reportDefect: (commandId: string, a: { assetId: string; description: string; unsafe: boolean }) =>
    call<{ defectId: string; number: string }>('report_defect', {
      p_command_id: commandId,
      p_asset_id: a.assetId,
      p_description: a.description,
      p_unsafe: a.unsafe,
    }),
  recordBatteryCheck: (commandId: string, a: BatteryCheckRequest) =>
    call<{ checkId: string; grounded: boolean }>('record_battery_check', {
      p_command_id: commandId,
      p_asset_id: a.assetId,
      p_checked_on: a.checkedOn,
      p_health_pct: a.healthPct,
      p_resistance_mohm: a.resistanceMohm,
      p_imbalance_mv: a.imbalanceMv,
      p_swelling: a.swelling,
      p_damage: a.damage,
      p_charge_state: a.chargeState,
      p_notes: a.notes,
    }),
};

export type CheckoutRequest = {
  projectId: string;
  assetIds: string[];
  kitIds: string[];
  crewIds: string[];
  gcpQuantity: number;
  gcpSiteId: string | null;
  deployedOn: string;
};

export type FlightRequest = {
  deploymentId: string;
  droneId: string;
  pilotId: string;
  flownOn: string;
  /** Minutes typed in, as hours; null when the take-off and landing times are given. */
  hours: string | null;
  mission: string;
  tookOffAt: string | null;
  landedAt: string | null;
  landings: number;
  cycles: number;
  images: number;
  batteryIds: string[];
  mediaIds: string[];
  ppkBaseId: string | null;
  notes: string;
};

export type SurveyRequest = {
  deploymentId: string;
  surveyorId: string;
  surveyedOn: string;
  hours: string;
  mode: 'rtk' | 'ppk' | 'static';
  baseId: string | null;
  roverIds: string[];
  controllerId: string | null;
  batteryIds: string[];
  areaHa: string | null;
  points: number;
  fixRate: string | null;
  notes: string;
};

export type BatteryCheckRequest = {
  assetId: string;
  checkedOn: string;
  healthPct: number | null;
  resistanceMohm: string | null;
  imbalanceMv: number | null;
  swelling: boolean;
  damage: boolean;
  chargeState: 'storage' | 'full' | 'low' | 'unknown';
  notes: string;
};
