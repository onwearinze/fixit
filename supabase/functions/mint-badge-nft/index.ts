import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { createUmi } from "npm:@metaplex-foundation/umi-bundle-defaults@1.2.0";
import { keypairIdentity, generateSigner, publicKey } from "npm:@metaplex-foundation/umi@1.4.1";
import { create, mplCore } from "npm:@metaplex-foundation/mpl-core@1.10.0";
import { base58 } from "npm:@metaplex-foundation/umi@1.4.1/serializers";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;
const SIGNER_SECRET = Deno.env.get("FIXIT_NFT_SIGNER_SECRET") || "";
const SITE = "https://fixit9ja.org";
const BUCKET = "fixit-badge-nft-metadata";
const BADGES: Record<string,{tier:number;image:string;threshold:string}> = {
  Beginner:{tier:1,image:"Badge_1_Beginner_Wooden.png",threshold:"1 qualifying point"},
  Contributor:{tier:2,image:"Badge_2_Contributor_Bronze.png",threshold:"1,000 qualifying points"},
  "Community Advocate":{tier:3,image:"Badge_3_Community_Advocate_Silver.png",threshold:"10,000 qualifying points"},
  "Change Maker":{tier:4,image:"Badge_4_Change_Maker_Gold.png",threshold:"100,000 qualifying points"},
  "Community Champion":{tier:5,image:"Badge_5_Community_Champion_Platinum.png",threshold:"1,000,000 qualifying points"},
  Ruby:{tier:6,image:"Badge_6_Ruby.png",threshold:"10,000,000 qualifying points"},
  Diamond:{tier:7,image:"Badge_7_Diamond.png",threshold:"10,000,000 qualifying points and 30 state-wide first-place appearances"}
};
const cors = {
  "Access-Control-Allow-Origin":"https://fixit9ja.org",
  "Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods":"POST, OPTIONS",
  "Content-Type":"application/json"
};
const respond=(status:number,body:Record<string,unknown>)=>new Response(JSON.stringify(body),{status,headers:cors});
const service=createClient(SUPABASE_URL,SERVICE_KEY,{auth:{persistSession:false,autoRefreshToken:false}});

Deno.serve(async(req)=>{
  if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
  if(req.method!=="POST")return respond(405,{success:false,message:"Method not allowed."});
  const authorization=req.headers.get("Authorization")||"";
  if(!authorization.startsWith("Bearer "))return respond(401,{success:false,message:"Sign in to claim a badge NFT."});
  const token=authorization.slice(7);
  const userClient=createClient(SUPABASE_URL,ANON_KEY,{global:{headers:{Authorization:`Bearer ${token}`}},auth:{persistSession:false,autoRefreshToken:false}});
  const {data:{user},error:userError}=await userClient.auth.getUser(token);
  if(userError||!user)return respond(401,{success:false,message:"Your FixIt session could not be verified."});

  let claimId:string|undefined;
  let mintConfirmed=false;
  try{
    const body=await req.json();
    const badge=String(body?.badge||"");
    const walletAddress=String(body?.wallet_address||"");
    const signedMessage=String(body?.message||"");
    const signatureBase64=String(body?.signature_base64||"");
    const signedAt=Number(body?.signed_at);
    const nonce=String(body?.nonce||"");
    const config=BADGES[badge];
    if(!config)return respond(400,{success:false,message:"Select a valid earned FixIt badge."});

    // Fail closed before wallet prompts or signing while administrators keep
    // the feature disabled or deployment readiness incomplete.
    const {data:flag,error:flagError}=await service.from("fixit_feature_flags")
      .select("enabled,implementation_ready")
      .eq("key","badge_nft_minting_enabled")
      .maybeSingle();
    if(flagError||flag?.enabled!==true||flag?.implementation_ready!==true)
      return respond(423,{success:false,message:"Badge NFT minting is locked by FixIt administrators."});
    if(!SIGNER_SECRET)
      return respond(503,{success:false,message:"Badge NFT minting is not configured yet. Please try again later."});

    if(walletAddress.length<32||walletAddress.length>44)return respond(400,{success:false,message:"The Solana wallet address is invalid."});
    let walletPublicKey:Uint8Array;
    try{walletPublicKey=base58.deserialize(walletAddress)[0]}catch{return respond(400,{success:false,message:"The Solana wallet address is invalid."})}
    if(!Number.isFinite(signedAt)||Math.abs(Date.now()-signedAt)>5*60*1000||nonce.length<16||nonce.length>100)return respond(400,{success:false,message:"Wallet verification has expired. Please sign a new request."});
    const expectedMessage=`FixIt 9ja badge NFT claim\\nuser:${user.id}\\nbadge:${badge}\\nwallet:${walletAddress}\\ntimestamp:${signedAt}\\nnonce:${nonce}`;
    if(signedMessage!==expectedMessage)return respond(400,{success:false,message:"Wallet verification message does not match this claim."});
    let signatureBytes:Uint8Array;
    try{signatureBytes=Uint8Array.from(atob(signatureBase64),char=>char.charCodeAt(0))}catch{return respond(400,{success:false,message:"Wallet signature is invalid."})}
    try{
      const walletKey=await crypto.subtle.importKey("raw",walletPublicKey,{name:"Ed25519"},false,["verify"]);
      const valid=await crypto.subtle.verify({name:"Ed25519"},walletKey,signatureBytes,new TextEncoder().encode(signedMessage));
      if(!valid)return respond(403,{success:false,message:"Wallet ownership could not be verified."});
    }catch{return respond(403,{success:false,message:"Wallet ownership could not be verified."})}
    const {data:earned,error:earnedError}=await service.from("community_badges_earned").select("badge,awarded_at,tier,qualifying_points_at_award").eq("user_id",user.id).eq("badge",badge).maybeSingle();
    if(earnedError||!earned)return respond(403,{success:false,message:"Only permanently earned badges can be minted."});

    const {data:existing}=await service.from("fixit_badge_nft_claims").select("*").eq("user_id",user.id).eq("badge",badge).maybeSingle();
    if(existing?.status==="minted")return respond(200,{success:true,already_minted:true,badge,asset_address:existing.asset_address,transaction_signature:existing.transaction_signature,network:"devnet"});
    if(existing?.status==="pending")return respond(409,{success:false,message:"A mint request for this badge is already processing or awaiting reconciliation."});

    const claimPayload={user_id:user.id,badge,wallet_address:walletAddress,wallet_signature_nonce:nonce,network:"devnet",status:"pending",updated_at:new Date().toISOString(),error_message:null};
    if(existing?.status==="failed"){
      const {data:reserved,error:reserveError}=await service.from("fixit_badge_nft_claims").update(claimPayload).eq("id",existing.id).eq("status",existing.status).select("id").maybeSingle();
      if(reserveError||!reserved)return respond(409,{success:false,message:"This badge claim is already being processed. Refresh your profile and try again."});
      claimId=reserved.id;
    }else{
      const {data:reserved,error:reserveError}=await service.from("fixit_badge_nft_claims").insert(claimPayload).select("id").single();
      if(reserveError||!reserved)return respond(409,{success:false,message:"A claim already exists or could not be reserved. Refresh your profile and try again."});
      claimId=reserved.id;
    }

    const metadata={
      name:`FixIt ${badge} Achievement`,
      symbol:"FIXITBADGE",
      description:`A permanent ${badge} recognition badge awarded by FixIt 9ja. This NFT is minted on Solana Devnet for testing and has no monetary value.`,
      image:`${SITE}/assets/badges/${config.image}`,
      external_url:SITE,
      attributes:[
        {trait_type:"Platform",value:"FixIt 9ja"},
        {trait_type:"Achievement",value:badge},
        {trait_type:"Tier",value:config.tier},
        {trait_type:"Qualification",value:config.threshold},
        {trait_type:"Awarded",value:earned.awarded_at},
        {trait_type:"Network",value:"Solana Devnet"}
      ],
      properties:{category:"image"}
    };
    const metadataPath=`${user.id}/${badge.toLowerCase().replaceAll(" ","-")}.json`;
    const {error:uploadError}=await service.storage.from(BUCKET).upload(metadataPath,new Blob([JSON.stringify(metadata)],{type:"application/json"}),{contentType:"application/json",upsert:true});
    if(uploadError)throw new Error(`NFT metadata storage failed: ${uploadError.message}`);
    const {data:publicMetadata}=service.storage.from(BUCKET).getPublicUrl(metadataPath);
    if(!publicMetadata?.publicUrl)throw new Error("NFT metadata URL could not be created.");

    const secret=JSON.parse(SIGNER_SECRET);
    if(!Array.isArray(secret)||secret.length!==64)throw new Error("FIXIT_NFT_SIGNER_SECRET must be a 64-byte Solana secret-key JSON array.");
    const umi=createUmi("https://api.devnet.solana.com","confirmed").use(mplCore());
    const signer=umi.eddsa.createKeypairFromSecretKey(new Uint8Array(secret));
    umi.use(keypairIdentity(signer));
    const asset=generateSigner(umi);
    const result=await create(umi,{
      asset,
      name:metadata.name,
      uri:publicMetadata.publicUrl,
      owner:publicKey(walletAddress)
    }).sendAndConfirm(umi);
    const signature=base58.deserialize(result.signature)[0];
    const assetAddress=asset.publicKey.toString();
    mintConfirmed=true;
    const {error:updateError}=await service.from("fixit_badge_nft_claims").update({
      status:"minted",asset_address:assetAddress,transaction_signature:signature,metadata_uri:publicMetadata.publicUrl,error_message:null,updated_at:new Date().toISOString()
    }).eq("id",claimId);
    if(updateError)throw new Error(`NFT minted but FixIt claim receipt could not be saved: ${updateError.message}`);
    return respond(200,{success:true,badge,asset_address:assetAddress,transaction_signature:signature,metadata_uri:publicMetadata.publicUrl,network:"devnet",explorer_url:`https://explorer.solana.com/address/${assetAddress}?cluster=devnet`});
  }catch(error){
    if(claimId && !mintConfirmed)await service.from("fixit_badge_nft_claims").update({status:"failed",error_message:error instanceof Error?error.message:"Unknown minting error",updated_at:new Date().toISOString()}).eq("id",claimId);
    return respond(500,{success:false,message:error instanceof Error?error.message:"NFT minting failed."});
  }
});