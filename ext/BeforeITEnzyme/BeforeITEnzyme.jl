module BeforeITEnzyme

import BeforeIT as Bit
using EnzymeCore: Annotation, BatchDuplicated, Const, Duplicated, EnzymeRules
using LinearAlgebra: BlasReal, Diagonal, SVD, svd

# Enzyme's static activity analysis already proves that WeightVectors.FixedSizeWeightVector
# (which stores only UInt64 weights) is inactive, so no custom rules are needed for the
# goods-market seller sampler.
#
# Custom rules for `Bit._svd` enable Enzyme to differentiate general m x n LAPACK SVDs used
# in `rfvar3` (e.g. `ModelCANVAS`'s `estimate_taylor_rule` and multi-lag VAR/VARX models),
# without type piracy on `LinearAlgebra.svd`.

function _svd_Fmat(S::AbstractVector{T}) where {T <: BlasReal}
    k = length(S)
    Fmat = Matrix{T}(undef, k, k)
    tol = eps(T) * (isempty(S) ? one(T) : maximum(abs, S)^2)
    @inbounds for j in 1:k, i in 1:k
        if i == j
            Fmat[i, j] = zero(T)
        else
            diff = S[j]^2 - S[i]^2
            Fmat[i, j] = abs(diff) > tol ? inv(diff) : zero(T)
        end
    end
    return Fmat
end

function _svd_Sinv(S::AbstractVector{T}) where {T <: BlasReal}
    s_tol = eps(T) * (isempty(S) ? one(T) : maximum(abs, S))
    return Diagonal([s > s_tol ? inv(s) : zero(T) for s in S])
end

function _svd_pullback!(dX::AbstractMatrix{T}, F::SVD{T}, dF::SVD{T}) where {T <: BlasReal}
    U, S, Vt = F.U, F.S, F.Vt
    dU, dS, dVt = dF.U, dF.S, dF.Vt
    m, k = size(U)
    n = size(Vt, 2)

    Fmat = _svd_Fmat(S)
    UtdU = U' * dU
    V = Vt'
    dV = dVt'
    VtdV = V' * dV
    Sdiag = Diagonal(S)

    core = Diagonal(dS) + (Fmat .* (UtdU - UtdU')) * Sdiag + Sdiag * (Fmat .* (VtdV - VtdV'))
    dX .+= U * core * Vt

    if m > k || n > k
        Sinv = _svd_Sinv(S)
        if m > k
            dX .+= ((dU - U * UtdU) * Sinv) * Vt
        end
        if n > k
            dX .+= U * (Sinv * (dV - V * VtdV)')
        end
    end
    return nothing
end

function _svd_pushforward(F::SVD{T}, dX::AbstractMatrix{T}) where {T <: BlasReal}
    U, S, Vt = F.U, F.S, F.Vt
    V = Vt'
    m, k = size(U)
    n = size(Vt, 2)

    P = U' * dX * V
    dS = [P[i, i] for i in 1:k]
    Fmat = _svd_Fmat(S)
    Sdiag = Diagonal(S)

    dU = U * (Fmat .* (P * Sdiag + Sdiag * P'))
    dV = V * (Fmat .* (Sdiag * P + P' * Sdiag))

    if m > k || n > k
        Sinv = _svd_Sinv(S)
        if m > k
            dU .+= (dX * V - U * P) * Sinv
        end
        if n > k
            dV .+= (dX' * U - V * P') * Sinv
        end
    end
    return SVD(dU, dS, copy(dV'))
end

_zero_svd(F::SVD) = SVD(zero(F.U), zero(F.S), zero(F.Vt))

function _fwd_return(config::EnzymeRules.FwdConfig, primal, shadow)
    if EnzymeRules.needs_primal(config) && EnzymeRules.needs_shadow(config)
        return EnzymeRules.width(config) == 1 ? Duplicated(primal, shadow) : BatchDuplicated(primal, shadow)
    elseif EnzymeRules.needs_shadow(config)
        return shadow
    elseif EnzymeRules.needs_primal(config)
        return primal
    else
        return nothing
    end
end

function EnzymeRules.forward(
        config::EnzymeRules.FwdConfig,
        ::Const{typeof(Bit._svd)},
        ::Type{RT},
        X::Annotation{<:Matrix{T}},
    ) where {RT, T <: BlasReal}
    F = svd(X.val)
    N = EnzymeRules.width(config)
    shadow = if !EnzymeRules.needs_shadow(config)
        nothing
    elseif X isa Const || RT <: Const
        N == 1 ? _zero_svd(F) : ntuple(_ -> _zero_svd(F), Val(N))
    elseif N == 1
        _svd_pushforward(F, X.dval)
    else
        ntuple(b -> _svd_pushforward(F, X.dval[b]), Val(N))
    end
    return _fwd_return(config, F, shadow)
end

function EnzymeRules.augmented_primal(
        config::EnzymeRules.RevConfig,
        ::Const{typeof(Bit._svd)},
        ::Type{RT},
        X::Annotation{<:Matrix{T}},
    ) where {RT, T <: BlasReal}
    F = svd(X.val)
    primal = EnzymeRules.needs_primal(config) ? F : nothing
    N = EnzymeRules.width(config)
    shadow = if EnzymeRules.needs_shadow(config)
        N == 1 ? _zero_svd(F) : ntuple(_ -> _zero_svd(F), Val(N))
    else
        nothing
    end
    return EnzymeRules.AugmentedReturn(primal, shadow, (F, shadow))
end

function EnzymeRules.reverse(
        config::EnzymeRules.RevConfig,
        ::Const{typeof(Bit._svd)},
        ::Type{RT},
        tape,
        X::Annotation{<:Matrix{T}},
    ) where {RT, T <: BlasReal}
    F, shadow = tape
    if !(X isa Const) && shadow !== nothing
        N = EnzymeRules.width(config)
        if N == 1
            _svd_pullback!(X.dval, F, shadow)
            fill!(shadow.U, zero(T))
            fill!(shadow.S, zero(T))
            fill!(shadow.Vt, zero(T))
        else
            for b in 1:N
                _svd_pullback!(X.dval[b], F, shadow[b])
                fill!(shadow[b].U, zero(T))
                fill!(shadow[b].S, zero(T))
                fill!(shadow[b].Vt, zero(T))
            end
        end
    end
    return (nothing,)
end

end
