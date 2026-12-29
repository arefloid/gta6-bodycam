// Runs lens.hlsl over the back buffer with the command list ViceHook hands out.
#pragma once
#include <d3d12.h>
#include <wrl/client.h>
#include <vector>
#include "main.h"
#include "motion.h"
#include "vs.h"
#include "light.h"
#include "bright.h"
#include "record.h"
#include "wipe.h"

struct Look { float fisheye = 1, fringe = 1, soft = 1, glow = 1, cold = 1, grain = 1, mask = 1, exposure = 1, wide = 1, clean = 1; };

struct Frame { float x, y, half, strong; };          // a face on the game's flat picture: 0 to 1, half a side in widths

class Lens {
    template <class T> using Ptr = Microsoft::WRL::ComPtr<T>;
    struct Sized { Ptr<ID3D12Resource> copy, glow; Ptr<ID3D12DescriptorHeap> srv, rtv; };
    Ptr<ID3D12Device> dev;
    Ptr<ID3D12RootSignature> root;
    Ptr<ID3D12PipelineState> lightPso, glowPso, recordPso, wipePso;
    Ptr<ID3D12Resource> light;
    Sized now;
    std::vector<std::pair<int, Sized>> old;      // the GPU may still read them: kept for some pictures
    int width = 0, height = 0, shown = 0;
    DXGI_FORMAT format = DXGI_FORMAT_UNKNOWN;
    bool fresh = true;

    static D3D12_RESOURCE_BARRIER barrier(ID3D12Resource* r, D3D12_RESOURCE_STATES a, D3D12_RESOURCE_STATES b) {
        D3D12_RESOURCE_BARRIER x{};
        x.Type = D3D12_RESOURCE_BARRIER_TYPE_TRANSITION;
        x.Transition = {r, D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES, a, b};
        return x;
    }
    bool texture(int w, int h, DXGI_FORMAT f, bool target, D3D12_RESOURCE_STATES state, Ptr<ID3D12Resource>& out) {
        D3D12_HEAP_PROPERTIES heap{}; heap.Type = D3D12_HEAP_TYPE_DEFAULT;
        D3D12_RESOURCE_DESC d{};
        d.Dimension = D3D12_RESOURCE_DIMENSION_TEXTURE2D;
        d.Width = UINT64(w); d.Height = UINT(h); d.DepthOrArraySize = 1; d.MipLevels = 1; d.Format = f; d.SampleDesc.Count = 1;
        d.Flags = target ? D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET : D3D12_RESOURCE_FLAG_NONE;
        return SUCCEEDED(dev->CreateCommittedResource(&heap, D3D12_HEAP_FLAG_NONE, &d, state, nullptr, IID_PPV_ARGS(&out)));
    }
    bool pipeline(const void* ps, size_t n, DXGI_FORMAT f, bool blend, Ptr<ID3D12PipelineState>& out) {
        D3D12_GRAPHICS_PIPELINE_STATE_DESC d{};
        d.pRootSignature = root.Get();
        d.VS = {g_vs, sizeof(g_vs)}; d.PS = {ps, n};
        auto& b = d.BlendState.RenderTarget[0];
        b.RenderTargetWriteMask = D3D12_COLOR_WRITE_ENABLE_ALL;
        b.BlendEnable = blend;
        b.SrcBlend = D3D12_BLEND_SRC_ALPHA; b.DestBlend = D3D12_BLEND_INV_SRC_ALPHA; b.BlendOp = D3D12_BLEND_OP_ADD;
        b.SrcBlendAlpha = D3D12_BLEND_ONE; b.DestBlendAlpha = D3D12_BLEND_ZERO; b.BlendOpAlpha = D3D12_BLEND_OP_ADD;
        d.SampleMask = ~0u;
        d.RasterizerState.FillMode = D3D12_FILL_MODE_SOLID; d.RasterizerState.CullMode = D3D12_CULL_MODE_NONE;
        d.PrimitiveTopologyType = D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE;
        d.NumRenderTargets = 1; d.RTVFormats[0] = f; d.SampleDesc.Count = 1;
        return SUCCEEDED(dev->CreateGraphicsPipelineState(&d, IID_PPV_ARGS(&out)));
    }
    bool start(ID3D12Device* device, DXGI_FORMAT f) {
        *this = Lens();
        dev = device; format = f;
        D3D12_DESCRIPTOR_RANGE range{D3D12_DESCRIPTOR_RANGE_TYPE_SRV, 3, 0, 0, 0};
        D3D12_ROOT_PARAMETER p[2]{};
        p[0].ParameterType = D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS; p[0].Constants = {0, 0, 52};
        p[1].ParameterType = D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE; p[1].DescriptorTable = {1, &range};
        p[1].ShaderVisibility = D3D12_SHADER_VISIBILITY_PIXEL;
        D3D12_STATIC_SAMPLER_DESC s{};
        s.Filter = D3D12_FILTER_MIN_MAG_MIP_LINEAR;
        s.AddressU = s.AddressV = s.AddressW = D3D12_TEXTURE_ADDRESS_MODE_MIRROR;
        s.MaxLOD = D3D12_FLOAT32_MAX; s.ComparisonFunc = D3D12_COMPARISON_FUNC_ALWAYS;
        s.ShaderVisibility = D3D12_SHADER_VISIBILITY_PIXEL;
        D3D12_ROOT_SIGNATURE_DESC d{2, p, 1, &s, D3D12_ROOT_SIGNATURE_FLAG_NONE};
        Ptr<ID3DBlob> blob, err;
        return SUCCEEDED(D3D12SerializeRootSignature(&d, D3D_ROOT_SIGNATURE_VERSION_1, &blob, &err))
            && SUCCEEDED(dev->CreateRootSignature(0, blob->GetBufferPointer(), blob->GetBufferSize(), IID_PPV_ARGS(&root)))
            && pipeline(g_light, sizeof(g_light), DXGI_FORMAT_R16G16B16A16_FLOAT, true, lightPso)
            && pipeline(g_bright, sizeof(g_bright), DXGI_FORMAT_R11G11B10_FLOAT, false, glowPso)
            && pipeline(g_record, sizeof(g_record), f, false, recordPso)
            && pipeline(g_wipe, sizeof(g_wipe), f, false, wipePso)
            && texture(1, 1, DXGI_FORMAT_R16G16B16A16_FLOAT, true, D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE, light);
    }
    bool size(ID3D12Resource* back, int w, int h) {
        if (now.copy) old.push_back({shown + 30, now});
        now = Sized(); width = height = 0;
        const DXGI_FORMAT raw = back->GetDesc().Format;
        D3D12_DESCRIPTOR_HEAP_DESC s{D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV, 3, D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE, 0};
        D3D12_DESCRIPTOR_HEAP_DESC r{D3D12_DESCRIPTOR_HEAP_TYPE_RTV, 2, D3D12_DESCRIPTOR_HEAP_FLAG_NONE, 0};
        if (!texture(w, h, raw, false, D3D12_RESOURCE_STATE_COPY_DEST, now.copy)
            || !texture((w + 7) / 8, (h + 7) / 8, DXGI_FORMAT_R11G11B10_FLOAT, true, D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE, now.glow)
            || FAILED(dev->CreateDescriptorHeap(&s, IID_PPV_ARGS(&now.srv)))
            || FAILED(dev->CreateDescriptorHeap(&r, IID_PPV_ARGS(&now.rtv)))) { now = Sized(); return false; }
        auto at = now.srv->GetCPUDescriptorHandleForHeapStart();
        const UINT step = dev->GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV);
        D3D12_SHADER_RESOURCE_VIEW_DESC v{};
        v.Format = format; v.ViewDimension = D3D12_SRV_DIMENSION_TEXTURE2D;
        v.Shader4ComponentMapping = D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING; v.Texture2D.MipLevels = 1;
        dev->CreateShaderResourceView(now.copy.Get(), &v, at); at.ptr += step;
        dev->CreateShaderResourceView(light.Get(), nullptr, at); at.ptr += step;
        dev->CreateShaderResourceView(now.glow.Get(), nullptr, at);
        auto rt = now.rtv->GetCPUDescriptorHandleForHeapStart();
        dev->CreateRenderTargetView(light.Get(), nullptr, rt);
        rt.ptr += dev->GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_RTV);
        dev->CreateRenderTargetView(now.glow.Get(), nullptr, rt);
        width = w; height = h;
        return true;
    }

public:
    bool failed = false;
    // fade 0..1 brings the lens in and out, dt in seconds.
    void draw(const VhPresent* f, const Look& k, const Shake& m, float fade, float dt, float seed, const Frame* faces = nullptr, int count = 0) {
        auto* list = static_cast<ID3D12GraphicsCommandList*>(f->commandList);
        auto* back = static_cast<ID3D12Resource*>(f->backBuffer);
        auto* device = static_cast<ID3D12Device*>(f->device);
        if (device != dev.Get() || DXGI_FORMAT(f->format) != format) {
            failed = !start(device, DXGI_FORMAT(f->format));
            if (failed) { dev = device; format = DXGI_FORMAT(f->format); }
        }
        if (failed) return;
        shown++;
        while (!old.empty() && old.front().first < shown) old.erase(old.begin());
        if ((f->width != width || f->height != height) && !size(back, f->width, f->height)) { failed = true; return; }

        const float aspect = float(width) / height;
        const float side = 1 - (0.07f * k.wide - 0.04f) * fade;   // 0.97: all the game shows fits between the dark edges
        float c[52] = {
            aspect, 1.04f * k.fisheye * fade, m.x * fade, m.y * fade,
            cosf(m.roll * fade), sinf(m.roll * fade), 1 + (m.zoom - 1) * fade, m.skew * fade,
            m.maskX, m.maskY, side + 0.03f + (1 - fade) * 0.6f, k.mask * fade,
            k.fringe * fade, k.soft * fade, k.glow * fade, k.cold,
            k.grain * fade, seed, k.exposure, fresh ? 1.0f : 1 - expf(-1.8f * dt),
            1.0f / width, 1.0f / height, m.broken * fade, fade,
            side, k.clean * fade, 0, 0,     // then the faces
        };
        fresh = false;
        for (int i = 0; i < count && i < 6; i++) {       // the way of a ray through the glass, backwards (see THROUGH in lens.hlsl)
            const float b = c[1], tb = tanf(b);
            auto back = [&](float u, float v, float& X, float& Y) {
                float x = (u * 2 - 1) * aspect, y = v * 2 - 1;
                x -= c[7] * y;
                x = (x - c[2]) / c[6]; y = (y - c[3]) / c[6];
                const float px = x * c[4] + y * c[5], py = -x * c[5] + y * c[4], r = sqrtf(px * px + py * py) / aspect;
                const float n = b > 0.02f && r > 1e-4f ? side / b * atanf(r * tb) / r : side * (b > 0.02f ? tb / b : 1);
                X = px * n; Y = py * n;
            };
            float x, y, x1, y1, x2, y2;
            back(faces[i].x, faces[i].y, x, y);
            back(faces[i].x + faces[i].half, faces[i].y, x1, y1);
            back(faces[i].x, faces[i].y + faces[i].half * aspect, x2, y2);
            const float half = 0.5f * (hypotf(x1 - x, y1 - y) + hypotf(x2 - x, y2 - y));
            float* f4 = c + 28 + i * 4;
            f4[0] = x; f4[1] = y; f4[2] = half < 0.016f ? 0.016f : half; f4[3] = faces[i].strong * fade;
        }

        D3D12_RESOURCE_BARRIER a[] = {barrier(back, D3D12_RESOURCE_STATE_RENDER_TARGET, D3D12_RESOURCE_STATE_COPY_SOURCE)};
        list->ResourceBarrier(1, a);
        list->CopyResource(now.copy.Get(), back);
        const auto PS = D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE, RT = D3D12_RESOURCE_STATE_RENDER_TARGET;
        D3D12_RESOURCE_BARRIER b[] = {barrier(back, D3D12_RESOURCE_STATE_COPY_SOURCE, RT),
            barrier(now.copy.Get(), D3D12_RESOURCE_STATE_COPY_DEST, PS), barrier(light.Get(), PS, RT), barrier(now.glow.Get(), PS, RT)};
        list->ResourceBarrier(4, b);
        ID3D12DescriptorHeap* heaps[] = {now.srv.Get()};
        list->SetDescriptorHeaps(1, heaps);
        list->SetGraphicsRootSignature(root.Get());
        list->SetGraphicsRoot32BitConstants(0, 52, c, 0);
        list->SetGraphicsRootDescriptorTable(1, now.srv->GetGPUDescriptorHandleForHeapStart());
        list->IASetPrimitiveTopology(D3D_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
        auto rt = now.rtv->GetCPUDescriptorHandleForHeapStart();
        if (k.clean > 0) {      // the middle is drawn clean into the game's picture, and copied over the copy
            const int half = height * 9 / 100, x = width / 2, y = height / 2;
            const D3D12_RECT r{x - half, y - half, x + half, y + half};
            pass(list, wipePso.Get(), D3D12_CPU_DESCRIPTOR_HANDLE{SIZE_T(f->rtv)}, width, height, &r);
            const auto SRC = D3D12_RESOURCE_STATE_COPY_SOURCE, DST = D3D12_RESOURCE_STATE_COPY_DEST;
            D3D12_RESOURCE_BARRIER to[] = {barrier(back, RT, SRC), barrier(now.copy.Get(), PS, DST)}, from[] = {barrier(back, SRC, RT), barrier(now.copy.Get(), DST, PS)};
            list->ResourceBarrier(2, to);
            D3D12_TEXTURE_COPY_LOCATION d{}, s{};
            d.pResource = now.copy.Get(); s.pResource = back;
            const D3D12_BOX box{UINT(r.left), UINT(r.top), 0, UINT(r.right), UINT(r.bottom), 1};
            list->CopyTextureRegion(&d, box.left, box.top, 0, &s, &box);
            list->ResourceBarrier(2, from);
        }
        pass(list, lightPso.Get(), rt, 1, 1);
        rt.ptr += dev->GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_RTV);
        pass(list, glowPso.Get(), rt, (width + 7) / 8, (height + 7) / 8);
        D3D12_RESOURCE_BARRIER e[] = {barrier(light.Get(), RT, PS), barrier(now.glow.Get(), RT, PS)};
        list->ResourceBarrier(2, e);
        pass(list, recordPso.Get(), D3D12_CPU_DESCRIPTOR_HANDLE{SIZE_T(f->rtv)}, width, height);
        D3D12_RESOURCE_BARRIER z[] = {barrier(now.copy.Get(), PS, D3D12_RESOURCE_STATE_COPY_DEST)};
        list->ResourceBarrier(1, z);
    }

private:
    static void pass(ID3D12GraphicsCommandList* list, ID3D12PipelineState* pso, D3D12_CPU_DESCRIPTOR_HANDLE rt, int w, int h,
            const D3D12_RECT* part = nullptr) {
        const D3D12_VIEWPORT v{0, 0, float(w), float(h), 0, 1};
        const D3D12_RECT r{0, 0, w, h};
        list->SetPipelineState(pso);
        list->RSSetViewports(1, &v); list->RSSetScissorRects(1, part ? part : &r);
        list->OMSetRenderTargets(1, &rt, FALSE, nullptr);
        list->DrawInstanced(3, 1, 0, 0);
    }
};
