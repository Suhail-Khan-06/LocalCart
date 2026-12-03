/** Identity extracted from a verified Firebase ID token. */
export interface VerifiedIdentity {
  uid: string;
  email?: string;
  emailVerified: boolean;
  name?: string;
  signInProvider?: string;
}

/** Verifies a bearer token and returns the identity, or throws if invalid/expired. */
export interface TokenVerifier {
  verify(token: string): Promise<VerifiedIdentity>;
}
