export const MAX_PUNCH_MS=18*60*60*1000;
export function needsClockoutRecovery(card,now=new Date()){
 return !!card&&!card.clock_out&&+new Date(now)-+new Date(card.clock_in)>=MAX_PUNCH_MS;
}
export function validateRecoveredTimes(clockIn,clockOut,now=new Date()){
 const start=+new Date(clockIn),end=+new Date(clockOut);
 return Number.isFinite(start)&&Number.isFinite(end)&&end>start&&end-start<MAX_PUNCH_MS&&end<=+new Date(now);
}
