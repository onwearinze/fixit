export type DonationWallet = { coin: string; network: string; address: string };

// Add only verified addresses. Never reuse an address across incompatible networks.
export const donationWallets: DonationWallet[] = [];
