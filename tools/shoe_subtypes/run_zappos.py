from exp_adapter import *
tp, tX, ty, tc = load_test(); vp, vX, vy, vc = load_indomain()
zp, zX, zy = load_source("zappos")
zX, zp, zy, dr = dedupe(zX, zp, zy, [tX, vX]); print("zappos", len(zy), "atilan", len(dr))
m = cc(); T = m._get_text_features().float().cpu()[[m.CATEGORIES.index(k) for k in SHOES]]
def rep(name, fv, ft):
    v = accuracy(fv, vy, vc); t = accuracy(ft, ty, tc)
    print(f"{name:28s} val {v[0]:.1%} (emin {v[1]:.1%})  test {t[0]:.1%} (emin {t[1]:.1%})")
rep("zs", zs_logits(vX, T), zs_logits(tX, T))
for wd in [1e-4, 1e-2]:
    W = train_lp(zX, zy, wd=wd)
    with torch.no_grad():
        lv, lt = W(vX), W(tX)
    rep(f"lp wd={wd}", lv, lt)
    for a in [0.25, 0.5, 1, 2]:
        rep(f" zs+{a}*lp", zs_logits(vX,T)+a*lv, zs_logits(tX,T)+a*lt)
Y = onehot(zy)
for b in [3, 5.5]:
    for a in [0.5, 1, 2, 4]:
        f = lambda X: zs_logits(X,T) + a*torch.exp(-b*(1-X@zX.T)) @ Y
        rep(f"tip a={a} b={b}", f(vX), f(tX))
