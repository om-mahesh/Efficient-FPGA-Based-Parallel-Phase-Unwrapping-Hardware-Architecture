import numpy as np
from scipy.fftpack import dct, idct

def wrap_to_pi(x):
    return ((x + np.pi) % (2 * np.pi)) - np.pi

def compute_gamma_from_psi(psi_wrapped):
    # Matches RTL laplacian_unit_improved.v logic
    # 1. Forward Differences
    # Vertical: dx[i,j] = wrap(psi[i+1, j] - psi[i, j])
    # Horizontal: dy[i,j] = wrap(psi[i, j+1] - psi[i, j])
    # Boundary: Mask (0) at last row/col
    
    N = psi_wrapped.shape[0]
    dx = np.zeros((N,N))
    dy = np.zeros((N,N))
    
    for r in range(N):
        for c in range(N):
            # Vertical Diff (D_row)
            if r < N-1:
                diff = psi_wrapped[r+1, c] - psi_wrapped[r, c]
                dx[r, c] = wrap_to_pi(diff)
            else:
                dx[r, c] = 0.0 # Mask at Row End
            
            # Horizontal Diff (D_col)
            if c < N-1:
                diff = psi_wrapped[r, c+1] - psi_wrapped[r, c]
                dy[r, c] = wrap_to_pi(diff)
            else:
                dy[r, c] = 0.0 # Mask at Col End
                
    # 2. Laplacian = (dx[i] - dx[i-1]) + (dy[j] - dy[j-1])
    # Boundary: Prev is 0 at start
    gamma = np.zeros((N,N))
    for r in range(N):
        for c in range(N):
            term_dx = dx[r,c] - (dx[r-1,c] if r > 0 else 0.0)
            term_dy = dy[r,c] - (dy[r,c-1] if c > 0 else 0.0)
            gamma[r,c] = term_dx + term_dy
            
    return gamma

def wrap_phase(diff):
    return wrap_to_pi(diff)

def dct2_golden(input_image):
    # Type 2 DCT, orthonormal or scaled? 
    # RTL matches scipy.fftpack.dct(type=2, norm=None) * 2 or similar?
    # Our RTL DCT Logic: 2*N scale in forward pass (1D). Total 4*N^2?
    # Actually, let's use standard definition and align scaling later.
    # Standard Scipy DCT-II unnormalized.
    return dct(dct(input_image.T, type=2, norm=None).T, type=2, norm=None)

def freq_op_golden(Gamma, N):
    m = np.arange(N)
    n = np.arange(N)
    M, NN = np.meshgrid(m, n, indexing='ij')
    # Denom = 2*(cos(x)+cos(y)-2)
    denom = 2 * (np.cos(np.pi * M / N) + np.cos(np.pi * NN / N) - 2)
    denom[0,0] = 1.0 # Handle DC
    
    Phi = Gamma / denom
    Phi[0,0] = 0.0
    return Phi

def idct2_golden(Phi):
    N = Phi.shape[0]
    # IDCT-II
    res = idct(idct(Phi.T, type=2, norm=None).T, type=2, norm=None)
    
    # RTL Scaling Note:
    return res / (4.0 * N * N)

def run_golden_chain(psi_wrapped, N):
    gamma = compute_gamma_from_psi(psi_wrapped)
    Gamma = dct2_golden(gamma)
    Phi = freq_op_golden(Gamma, N)
    phi = idct2_golden(Phi)
    return gamma, Gamma, Phi, phi
