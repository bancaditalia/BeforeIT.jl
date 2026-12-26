"""
    search_and_matching!(model; parallel::Bool = false)

This function performs a search and matching algorithm for firms and for retail markets. It takes in a model object 
and an optional boolean argument for multi-threading. The function loops over all goods and performs the firms market 
and retail market operations for each good. Finally, it updates the aggregate variables based on the results of markets.

This function updates the model in-place and does not return any value.
"""
Base.@constprop :aggressive function search_and_matching!(model::AbstractModel; parallel = false)

    w_act, w_inact, firms, gov = model.w_act, model.w_inact, model.firms, model.gov
    banks, rotw, agg, prop = model.banks, model.rotw, model.agg, model.prop

    # Initialize variables for firms market
    a_sg, b_CF_g, P_f, S_f, S_f_, G_f, I_i_g, DM_i_g, P_bar_i_g,
        P_CF_i_g = initialize_variables_firms_market(firms, rotw, prop)

    # Initialize variables for retail market
    I, H, L, J, C_d_h, I_d_h, b_HH_g, b_CFH_g, c_E_g, c_G_g,
        Q_d_i_g, Q_d_m_g, C_h, I_h, C_j_g, C_l_g, P_bar_h_g,
        P_bar_CF_h_g, P_j_g, P_l_g = initialize_variables_retail_market(
        firms, rotw, prop, agg, w_act, w_inact, gov, banks
    )

    G = size(prop.b_HH_g, 1) # number of goods
    if parallel
        RETAIL_LOCK = ReentrantLock()
        Threads.@sync for g in 1:G
            Threads.@spawn _perform_market!(
                g, agg, gov, rotw, firms, I, H, L, J,
                a_sg, b_CF_g, P_f, S_f, S_f_, G_f,
                I_i_g, DM_i_g, P_bar_i_g, P_CF_i_g,
                C_d_h, I_d_h, b_HH_g, b_CFH_g, c_E_g, c_G_g,
                Q_d_i_g, Q_d_m_g, C_h, I_h, C_j_g, C_l_g,
                P_bar_h_g, P_bar_CF_h_g, P_j_g, P_l_g,
                RETAIL_LOCK, Val(true),
            )
        end
    else
        for g in 1:G
            _perform_market!(
                g, agg, gov, rotw, firms, I, H, L, J,
                a_sg, b_CF_g, P_f, S_f, S_f_, G_f,
                I_i_g, DM_i_g, P_bar_i_g, P_CF_i_g,
                C_d_h, I_d_h, b_HH_g, b_CFH_g, c_E_g, c_G_g,
                Q_d_i_g, Q_d_m_g, C_h, I_h, C_j_g, C_l_g,
                P_bar_h_g, P_bar_CF_h_g, P_j_g, P_l_g,
                nothing, Val(false),
            )
        end
    end

    return update_aggregate_variables!(
        agg, w_act, w_inact, firms, banks, gov, rotw, P_CF_i_g, I_i_g,
        P_bar_i_g, DM_i_g, C_h, I_h, Q_d_i_g, Q_d_m_g, C_j_g,
        C_l_g, P_bar_h_g, P_bar_CF_h_g, P_j_g, P_l_g,
    )
end

function _perform_market!(
        g, agg, gov, rotw, firms, I, H, L, J,
        a_sg, b_CF_g, P_f, S_f, S_f_, G_f,
        I_i_g, DM_i_g, P_bar_i_g, P_CF_i_g,
        C_d_h, I_d_h, b_HH_g, b_CFH_g, c_E_g, c_G_g,
        Q_d_i_g, Q_d_m_g, C_h, I_h, C_j_g, C_l_g,
        P_bar_h_g, P_bar_CF_h_g, P_j_g, P_l_g,
        RETAIL_LOCK, parallel::Val,
    )
    # retrieve all indices with good g
    F_g = findall(x -> x == g, G_f)
    S_fg = copy(S_f)
    S_fg_ = copy(S_f_)

    perform_firms_market!(
        g, firms, a_sg, b_CF_g, P_f, S_f, S_f_, I_i_g, DM_i_g,
        P_bar_i_g, P_CF_i_g, F_g, S_fg, S_fg_, G_f
    )

    return perform_retail_market!(
        g, agg, gov, rotw, I, H, L, J, C_d_h, I_d_h,
        b_HH_g, b_CFH_g, c_E_g, c_G_g, Q_d_i_g, Q_d_m_g,
        C_h, I_h, C_j_g, C_l_g, P_bar_h_g, P_bar_CF_h_g,
        P_j_g, P_l_g, S_fg, S_fg_, F_g, P_f, S_f, G_f,
        RETAIL_LOCK, parallel
    )
end

function update_aggregate_variables!(
        agg, w_act, w_inact, firms, banks, gov, rotw, P_CF_i_g, I_i_g,
        P_bar_i_g, DM_i_g, C_h, I_h, Q_d_i_g, Q_d_m_g, C_j_g, C_l_g,
        P_bar_h_g, P_bar_CF_h_g, P_j_g, P_l_g,
    )

    I = length(firms)
    H_W = length(w_act)
    H_inact = length(w_inact)
    H_banks = length(banks)

    I_i = vec(sum(I_i_g, dims = 2))
    DM_i = vec(sum(DM_i_g, dims = 2))
    P_bar_i = vec(sum(P_bar_i_g, dims = 2))
    P_CF_i = vec(sum(P_CF_i_g, dims = 2))

    Q_d_i = vec(sum(Q_d_i_g, dims = 2))
    Q_d_m = vec(sum(Q_d_m_g, dims = 2))

    gov.C_j = sum(C_j_g)
    rotw.C_l = sum(C_l_g)

    agg.P_bar_h = sum(P_bar_h_g)
    agg.P_bar_CF_h = sum(P_bar_CF_h_g)

    gov.P_j = sum(P_j_g)
    rotw.P_l = sum(P_l_g)

    P_CF_i[I_i .> 0] .= @view(P_CF_i[I_i .> 0]) ./ @view(I_i[I_i .> 0])
    P_bar_i[DM_i .> 0] .= @view(P_bar_i[DM_i .> 0]) ./ @view(DM_i[DM_i .> 0])

    agg.P_bar_h = sum(C_h) / agg.P_bar_h
    agg.P_bar_CF_h = sum(I_h) / zero_to_one(agg.P_bar_CF_h)
    gov.P_j = gov.C_j / gov.P_j
    rotw.P_l = rotw.C_l / rotw.P_l

    w_act.C_h .= @view(C_h[1:H_W])
    w_inact.C_h .= @view(C_h[(H_W + 1):(H_W + H_inact)])
    firms.C_h .= @view(C_h[(H_W + H_inact + 1):(H_W + H_inact + I)])
    banks.C_h .= @view(C_h[(H_W + H_inact + I + 1):(H_W + H_inact + I + H_banks)])

    w_act.I_h .= @view(I_h[1:H_W])
    w_inact.I_h .= @view(I_h[(H_W + 1):(H_W + H_inact)])
    firms.I_h .= @view(I_h[(H_W + H_inact + 1):(H_W + H_inact + I)])
    banks.I_h .= @view(I_h[(H_W + H_inact + I + 1):(H_W + H_inact + I + H_banks)])

    rotw.Q_d_m .= Q_d_m

    firms.I_i .= I_i
    firms.Q_d_i .= Q_d_i
    firms.P_bar_i .= P_bar_i
    firms.DM_i .= DM_i
    firms.P_CF_i .= P_CF_i

    # compute sales as minimum between supply and demand (internal and external)
    firms.Q_i .= min.(firms.Y_i .+ firms.S_i, firms.Q_d_i)
    rotw.Q_m = min.(rotw.Y_m, Q_d_m)

    # update households capital stock with investments
    w_act.K_h .+= w_act.I_h
    w_inact.K_h .+= w_inact.I_h
    firms.K_h .+= firms.I_h
    return banks.K_h .+= banks.I_h
end

function initialize_variables_retail_market(firms, rotw, prop, agg, w_act, w_inact, gov, banks)
    # ... Initialize all the variables ...

    # change some variables according to arguments of matlab function
    b_HH_g = agg.P_bar_g .* prop.b_HH_g / sum(agg.P_bar_g .* prop.b_HH_g)    #prop.b_HH_g
    b_CFH_g = agg.P_bar_g .* prop.b_CFH_g / sum(agg.P_bar_g .* prop.b_CFH_g) #prop.b_CFH_g
    c_G_g = agg.P_bar_g .* prop.c_G_g / sum(agg.P_bar_g .* prop.c_G_g)       #prop.c_G_g
    c_E_g = agg.P_bar_g .* prop.c_E_g / sum(agg.P_bar_g .* prop.c_E_g)       #prop.c_E_g

    G = size(agg.P_bar_g, 1)

    # retrieve some general lengths from existing arrays
    I = size(firms.P_i, 1)        # number of firms
    H_W = length(w_act)           # number of active households
    H_inact = length(w_inact)     # number of inactive households
    B = size(banks.E_k, 1)         # number of banks
    H = H_W + H_inact + I + B     # number of households
    L = size(rotw.C_d_l, 1)       # number of export partners
    J = size(gov.C_d_j, 1)        # number of government entities

    # define a global C_d_h and I_d_h
    C_d_h = [w_act.C_d_h; w_inact.C_d_h; firms.C_d_h; banks.C_d_h]
    I_d_h = [w_act.I_d_h; w_inact.I_d_h; firms.I_d_h; banks.I_d_h]

    # initialise some vectors of variables to zeros
    Q_d_i_g = zeros(typeFloat, size(firms.Y_i)..., G)
    Q_d_m_g = zeros(typeFloat, size(rotw.Y_m)..., G)

    C_h = zeros(typeFloat, H)
    I_h = zeros(typeFloat, H)

    C_j_g = zeros(typeFloat, 1, G)
    C_l_g = zeros(typeFloat, 1, G)

    P_bar_h_g = zeros(typeFloat, 1, G)
    P_bar_CF_h_g = zeros(typeFloat, 1, G)

    P_j_g = zeros(typeFloat, 1, G)
    P_l_g = zeros(typeFloat, 1, G)

    return I, H, L, J, C_d_h, I_d_h, b_HH_g, b_CFH_g, c_E_g, c_G_g, Q_d_i_g,
        Q_d_m_g, C_h, I_h, C_j_g, C_l_g, P_bar_h_g, P_bar_CF_h_g, P_j_g,
        P_l_g
end

function initialize_variables_firms_market(firms, rotw, prop)
    # ... Initialize all the variables ...

    # copy product variables for convenience
    a_sg = prop.a_sg
    b_CF_g = prop.b_CF_g

    G = length(prop.b_HH_g) # number of goods
    I = length(firms)                # number of firms

    # join internal and foreign firms arrays
    P_f = [firms.P_i; rotw.P_m]                     # price array (firms + foreign firms))
    S_f = [firms.Y_i + firms.S_i; rotw.Y_m]         # size array (firms + foreign firms)
    S_i_ = firms.K_i .* firms.kappa_i .- firms.Y_i  # (from matlab inputs)
    S_f_ = [S_i_; ones(size(rotw.Y_m)) .* Inf]      # Join S_i_ with an array of Infs of size(Y_m)
    G_f = [firms.G_i; collect(1:G)]                 # enlarge vector of final goods with foreign firms

    I_i_g = zeros(typeFloat, I, G)         # output
    P_CF_i_g = zeros(typeFloat, I, G)
    DM_i_g = zeros(typeFloat, I, G)
    P_bar_i_g = zeros(typeFloat, I, G)

    return a_sg, b_CF_g, P_f, S_f, S_f_, G_f, I_i_g, DM_i_g, P_bar_i_g, P_CF_i_g
end

@inline _buf(v::Vector) = @static VERSION >= v"1.11" ? v.ref.mem : v

function _firms_market_exchange!(DM_d_ig, DM_nominal_ig, S_fg, P_f, F_g, I_g, F_g_active, n_I)
    @inbounds for idx in 1:n_I
        i = I_g[idx]
        # select a random firm according to the probabilities
        e = rand(F_g_active)
        f = F_g[e]

        # selected firm has sufficient stock
        if S_fg[f] > DM_d_ig[i]
            S_fg[f] -= DM_d_ig[i]
            DM_nominal_ig[i] += DM_d_ig[i] * P_f[f]
            DM_d_ig[i] = 0.0
        else
            DM_d_ig[i] -= S_fg[f]
            DM_nominal_ig[i] += S_fg[f] * P_f[f]
            S_fg[f] = 0.0
            F_g_active[e] = 0.0
            iszero(F_g_active) && break
        end
    end
    return nothing
end

function _firms_market_spare_exchange!(DM_d_ig_, S_fg, S_fg_, F_g_, I_g, F_g_active, n_I)
    @inbounds for idx in 1:n_I
        i = I_g[idx]
        e = rand(F_g_active)
        f = F_g_[e]

        if S_fg_[f] > DM_d_ig_[i]
            S_fg[f] -= DM_d_ig_[i]
            S_fg_[f] -= DM_d_ig_[i]
            DM_d_ig_[i] = 0.0
        else
            DM_d_ig_[i] -= S_fg_[f]
            S_fg[f] -= S_fg_[f]
            S_fg_[f] = 0.0
            F_g_active[e] = 0.0
            iszero(F_g_active) && break
        end
    end
    return nothing
end

function _retail_market_exchange!(C_d_hg, C_real_hg, S_fg, P_f, F_g, H_g, F_g_active, n_H)
    @inbounds for idx in 1:n_H
        h = H_g[idx]
        e = rand(F_g_active)
        f = F_g[e]

        if S_fg[f] > C_d_hg[h] / P_f[f]
            S_fg[f] -= C_d_hg[h] / P_f[f]
            C_real_hg[h] += C_d_hg[h] / P_f[f]
            C_d_hg[h] = 0.0
        else
            C_d_hg[h] -= S_fg[f] * P_f[f]
            C_real_hg[h] += S_fg[f]
            S_fg[f] = 0.0
            F_g_active[e] = 0.0
            iszero(F_g_active) && break
        end
    end
    return nothing
end

function _retail_market_spare_exchange!(C_d_hg_, S_fg, S_fg_, P_f, F_g_, H_g, F_g_active, n_H)
    @inbounds for idx in 1:n_H
        h = H_g[idx]
        e = rand(F_g_active)
        f = F_g_[e]

        if S_fg_[f] > C_d_hg_[h] / P_f[f]
            S_fg[f] -= C_d_hg_[h] / P_f[f]
            S_fg_[f] -= C_d_hg_[h] / P_f[f]
            C_d_hg_[h] = 0.0
        else
            C_d_hg_[h] -= S_fg_[f] * P_f[f]
            S_fg[f] -= S_fg_[f]
            S_fg_[f] = 0.0
            F_g_active[e] = 0.0
            iszero(F_g_active) && break
        end
    end
    return nothing
end

"""
Perform the firms market exchange process
"""
@noinline function perform_firms_market!(
        g, firms, a_sg, b_CF_g, P_f, S_f, S_f_, I_i_g, DM_i_g, P_bar_i_g, P_CF_i_g,
        F_g, S_fg, S_fg_, G_f,
    )
    ##############################
    ######## FIRMS MARKET ########
    ##############################

    DM_d_ig = @view(a_sg[g, firms.G_i]) .* firms.DM_d_i + b_CF_g[g] .* firms.I_d_i
    DM_nominal_ig = zeros(typeFloat, size(DM_d_ig))

    # firms that have demand for good "g" participate as buyers
    I_g = findall(x -> x > 0.0, DM_d_ig)

    # keep firms that have positive stock of good "g"
    ufilter!(i -> S_fg[i] > 0.0, F_g)

    # continue exchanges until either demand or supply terminates

    # weights according to size and price
    F_g_active = create_weighted_sampler(P_f, S_f, F_g)

    while !isempty(I_g) && !iszero(F_g_active)

        # select buyers at random
        fshuffle!(I_g)
        _firms_market_exchange!(
            _buf(DM_d_ig), _buf(DM_nominal_ig), _buf(S_fg), _buf(P_f), _buf(F_g), _buf(I_g),
            F_g_active, length(I_g)
        )
        ufilter!(i -> DM_d_ig[i] > 0.0, I_g)
    end

    if !isempty(I_g)
        DM_d_ig_ = copy(DM_d_ig)
        F_g_ = findall(x -> x == g, G_f)
        ufilter!(i -> S_fg_[i] > 0.0 && S_f[i] > 0.0, F_g_)

        # weights according to size and price
        F_g_active = create_weighted_sampler(P_f, S_f, F_g_)

        while !isempty(I_g) && !iszero(F_g_active)

            fshuffle!(I_g)
            _firms_market_spare_exchange!(
                _buf(DM_d_ig_), _buf(S_fg), _buf(S_fg_), _buf(F_g_), _buf(I_g),
                F_g_active, length(I_g)
            )
            ufilter!(i -> DM_d_ig_[i] > 0.0, I_g)
        end
    end

    b_CF_gg = b_CF_g[g]
    G_i = firms.G_i
    DM_d_i = firms.DM_d_i
    I_d_i = firms.I_d_i
    @inbounds for i in eachindex(DM_d_ig)
        ad = a_sg[g, G_i[i]] * DM_d_i[i]
        bi = b_CF_gg * I_d_i[i]
        rem = DM_d_ig[i]
        ai = ad - pos(rem - bi)
        b_val = pos(bi - rem)
        ci = zero_to_one(ad + bi - rem)
        nom = DM_nominal_ig[i]
        DM_i_g[i, g] = ai
        I_i_g[i, g] = b_val
        P_bar_i_g[i, g] = nom * ai / ci
        P_CF_i_g[i, g] = nom * b_val / ci
    end

    return
end

"""
Perform the retail market exchange process
"""
@noinline function perform_retail_market!(
        g, agg, gov, rotw, I, H, L, J, C_d_h, I_d_h, b_HH_g, b_CFH_g,
        c_E_g, c_G_g, Q_d_i_g, Q_d_m_g, C_h, I_h, C_j_g, C_l_g, P_bar_h_g,
        P_bar_CF_h_g, P_j_g, P_l_g, S_fg, S_fg_, F_g, P_f, S_f, G_f,
        RETAIL_LOCK, parallel
    )
    ###############################
    ######## RETAIL MARKET ########
    ###############################

    C_d_hg = [
        b_HH_g[g] .* C_d_h .+ b_CFH_g[g] .* I_d_h
        c_E_g[g] .* rotw.C_d_l
        c_G_g[g] .* gov.C_d_j
    ]
    C_real_hg = zeros(typeFloat, size(C_d_hg))
    H_g = findall(x -> x > 0.0, C_d_hg)

    ufilter!(i -> S_fg[i] > 0.0, F_g)

    # weights according to size and price
    F_g_active = create_weighted_sampler(P_f, S_f, F_g)

    while !isempty(H_g) && !iszero(F_g_active)

        fshuffle!(H_g)
        _retail_market_exchange!(
            _buf(C_d_hg), _buf(C_real_hg), _buf(S_fg), _buf(P_f), _buf(F_g), _buf(H_g),
            F_g_active, length(H_g)
        )
        ufilter!(h -> C_d_hg[h] > 0.0, H_g)
    end

    if !isempty(H_g)
        C_d_hg_ = copy(C_d_hg)
        F_g_ = findall(x -> x == g, G_f)
        ufilter!(i -> S_fg_[i] > 0.0 && S_f[i] > 0.0, F_g_)

        # weights according to size and price
        F_g_active = create_weighted_sampler(P_f, S_f, F_g_)

        while !isempty(H_g) && !iszero(F_g_active)

            fshuffle!(H_g)
            _retail_market_spare_exchange!(
                _buf(C_d_hg_), _buf(S_fg), _buf(S_fg_), _buf(P_f), _buf(F_g_), _buf(H_g),
                F_g_active, length(H_g)
            )
            ufilter!(h -> C_d_hg_[h] > 0.0, H_g)
        end
    end

    @inbounds for i in 1:I
        Q_d_i_g[i, g] = S_f[i] - S_fg[i]
    end
    n_m = length(S_f) - I
    @inbounds for m_idx in 1:n_m
        Q_d_m_g[m_idx, g] = S_f[I + m_idx] - S_fg[I + m_idx]
    end

    c_G_gg = c_G_g[g]
    c_E_gg = c_E_g[g]
    sum_Cj = zero(typeFloat)
    sum_Pj = zero(typeFloat)
    @inbounds for j in 1:J
        sum_Cj += c_G_gg * gov.C_d_j[j] - C_d_hg[H + L + j]
        sum_Pj += C_real_hg[H + L + j]
    end
    C_j_g[g] = sum_Cj
    P_j_g[g] = sum_Pj

    sum_Cl = zero(typeFloat)
    sum_Pl = zero(typeFloat)
    @inbounds for l in 1:L
        sum_Cl += c_E_gg * rotw.C_d_l[l] - C_d_hg[H + l]
        sum_Pl += C_real_hg[H + l]
    end
    C_l_g[g] = sum_Cl
    P_l_g[g] = sum_Pl

    b_HH_gg = b_HH_g[g]
    b_CFH_gg = b_CFH_g[g]
    sum_a, sum_b, sum_c, sum_d = update_non_sector_vars!(
        C_h, I_h, C_real_hg, C_d_hg, C_d_h, I_d_h, b_HH_gg, b_CFH_gg, H, RETAIL_LOCK, parallel
    )

    denom_c = zero_to_one(sum_c)
    P_bar_h_g[g] = sum_a * sum_b / denom_c
    P_bar_CF_h_g[g] = sum_a * sum_d / denom_c

    return
end

function update_non_sector_vars!(
        C_h, I_h, C_real_hg, C_d_hg, C_d_h, I_d_h, b_HH_gg, b_CFH_gg, H, RETAIL_LOCK, ::Val{true}
    )
    return @lock RETAIL_LOCK update_non_sector_vars!(
        C_h, I_h, C_real_hg, C_d_hg, C_d_h, I_d_h, b_HH_gg, b_CFH_gg, H, nothing, Val(false)
    )
end

function update_non_sector_vars!(
        C_h, I_h, C_real_hg, C_d_hg, C_d_h, I_d_h, b_HH_gg, b_CFH_gg, H, RETAIL_LOCK, ::Val{false}
    )
    sum_a = zero(typeFloat)
    sum_b = zero(typeFloat)
    sum_c = zero(typeFloat)
    sum_d = zero(typeFloat)
    @inbounds for h in 1:H
        cd = C_d_h[h] * b_HH_gg
        id = b_CFH_gg * I_d_h[h]
        rem = C_d_hg[h]
        bh = cd - pos(rem - id)
        dh = pos(id - rem)
        sum_a += C_real_hg[h]
        sum_b += bh
        sum_c += cd + id - rem
        sum_d += dh
        C_h[h] += bh
        I_h[h] += dh
    end
    return sum_a, sum_b, sum_c, sum_d
end

function compute_price_size_weights(P_f, S_f, F_g)
    # price probability of being selected
    pr_price_f_v = @~ exp.(-2 .* @view(P_f[F_g]))
    pr_price_f_sum = sum(pr_price_f_v)
    pr_price_f = @~ pos.(pr_price_f_v ./ pr_price_f_sum)
    # size probability of being selected
    pr_size_f_v = @view(S_f[F_g])
    pr_size_f_sum = sum(pr_size_f_v)
    pr_size_f = @~ pr_size_f_v ./ pr_size_f_sum
    # total weight of being selected
    w_cum_f_ = @~ pr_price_f .+ pr_size_f
    return w_cum_f_
end

function create_weighted_sampler(P_f, S_f, F_g)
    isempty(F_g) && return WeightVectors.FixedSizeWeightVector(0)
    w_cum_f_ = compute_price_size_weights(P_f, S_f, F_g)
    return WeightVectors.FixedSizeWeightVector(w_cum_f_)
end
