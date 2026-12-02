export type NeedStatus = 'submitted'|'under_review'|'verified'|'verified_qualified'|'rejected'|'duplicate'|'resolved'|'archived';
export type VoteType = 'support'|'challenge';
export type Profile = {id:string; display_name:string; state:string; lga:string; community:string; locality_verified:boolean; role:'user'|'moderator'|'verifier'|'admin'; created_at?:string};
export type Need = {id:string; title:string; description:string; category:string; state:string; lga:string; community:string; people_affected:number; urgency:'low'|'medium'|'high'|'critical'; suggested_solution?:string|null; status:NeedStatus; created_at:string; reporter_id:string; support_count?:number; challenge_count?:number; verification_score?:number; priority_score?:number; evidence?:string[]};
