#pragma once
#include <windows.h>
#include <d3d11.h>
#include <d3dcompiler.h>
#include <wincodec.h>
#include <wrl/client.h>
#include <stdexcept>
#include <string>
#include <vector>
#include <cstdint>
#include <cstdio>
#include "gaze.hpp"

using Microsoft::WRL::ComPtr;
inline void checked(HRESULT hr,const char* operation) {
    if (FAILED(hr)) {
        char code[32];
        std::snprintf(code,sizeof(code)," (0x%08lx)",(unsigned long)hr);
        throw std::runtime_error(std::string(operation)+code);
    }
}

class Renderer {
    struct Uniforms {float time,w,h,follow,x,y,pad0,pad1;};
    static_assert(sizeof(Uniforms)==32);
    std::wstring path;
    int width,height;
    ComPtr<ID3D11Device> device;
    ComPtr<ID3D11DeviceContext> ctx;
    ComPtr<IDXGISwapChain> swap;
    ComPtr<ID3D11RenderTargetView> output,layer;
    ComPtr<ID3D11Texture2D> back;
    ComPtr<ID3D11ShaderResourceView> composite,images[4];
    ComPtr<ID3D11DepthStencilView> depth;
    ComPtr<ID3D11VertexShader> surface,screen;
    ComPtr<ID3D11PixelShader> tissue,finish;
    ComPtr<ID3D11Buffer> frame,indices;
    ComPtr<ID3D11SamplerState> sampler;
    ComPtr<ID3D11RasterizerState> raster;
    UINT count=0;

    ComPtr<ID3DBlob> compile(const char* name,const char* profile) {
        ComPtr<ID3DBlob> bytes,errors;
        auto hr=D3DCompileFromFile((path+L"eye.hlsl").c_str(),nullptr,nullptr,name,profile,
            D3DCOMPILE_ENABLE_STRICTNESS,0,&bytes,&errors);
        if(FAILED(hr) && errors) throw std::runtime_error((const char*)errors->GetBufferPointer());
        checked(hr,name);
        return bytes;
    }
    void loadImage(IWICImagingFactory* factory,const wchar_t* file,int index) {
        ComPtr<IWICBitmapDecoder> decoder;
        checked(factory->CreateDecoderFromFilename((path+file).c_str(),nullptr,GENERIC_READ,
            WICDecodeMetadataCacheOnLoad,&decoder),"Open PNG");
        ComPtr<IWICBitmapFrameDecode> src;
        checked(decoder->GetFrame(0,&src),"Decode PNG");
        ComPtr<IWICFormatConverter> convert;
        checked(factory->CreateFormatConverter(&convert),"WIC converter");
        checked(convert->Initialize(src.Get(),GUID_WICPixelFormat32bppRGBA,WICBitmapDitherTypeNone,
            nullptr,0,WICBitmapPaletteTypeCustom),"Convert RGBA");
        D3D11_TEXTURE2D_DESC d={};
        checked(convert->GetSize(&d.Width,&d.Height),"Texture size");
        if(d.Width>8192 || d.Height>8192) throw std::runtime_error("Invalid texture size");
        std::vector<BYTE> data(d.Width*d.Height*4);
        checked(convert->CopyPixels(nullptr,4*d.Width,(UINT)data.size(),data.data()),"Read pixels");
        d.Format=DXGI_FORMAT_R8G8B8A8_UNORM;
        d.ArraySize=d.SampleDesc.Count=1;
        d.BindFlags=D3D11_BIND_SHADER_RESOURCE|D3D11_BIND_RENDER_TARGET;
        d.MiscFlags=D3D11_RESOURCE_MISC_GENERATE_MIPS;
        ComPtr<ID3D11Texture2D> tex;
        checked(device->CreateTexture2D(&d,nullptr,&tex),"Texture allocation");
        ctx->UpdateSubresource(tex.Get(),0,nullptr,data.data(),d.Width*4,0);
        checked(device->CreateShaderResourceView(tex.Get(),nullptr,&images[index]),"Image view");
        ctx->GenerateMips(images[index].Get());
    }
    void createTargets() {
        checked(swap->GetBuffer(0,IID_PPV_ARGS(&back)),"Swap chain buffer");
        checked(device->CreateRenderTargetView(back.Get(),nullptr,&output),"Desktop target");
        D3D11_TEXTURE2D_DESC d={};
        d.Width=width; d.Height=height; d.ArraySize=d.SampleDesc.Count=1;
        d.Format=DXGI_FORMAT_R16G16B16A16_FLOAT;
        d.BindFlags=D3D11_BIND_SHADER_RESOURCE|D3D11_BIND_RENDER_TARGET;
        d.MiscFlags=D3D11_RESOURCE_MISC_GENERATE_MIPS;
        ComPtr<ID3D11Texture2D> color,z;
        checked(device->CreateTexture2D(&d,nullptr,&color),"HDR buffer");
        checked(device->CreateRenderTargetView(color.Get(),nullptr,&layer),"HDR target");
        checked(device->CreateShaderResourceView(color.Get(),nullptr,&composite),"HDR view");
        d.Format=DXGI_FORMAT_D32_FLOAT; d.MipLevels=1;
        d.BindFlags=D3D11_BIND_DEPTH_STENCIL; d.MiscFlags=0;
        checked(device->CreateTexture2D(&d,nullptr,&z),"Depth buffer");
        checked(device->CreateDepthStencilView(z.Get(),nullptr,&depth),"Depth view");
    }
public:
    Renderer(HWND window,int w,int h,const std::wstring& folder,bool test):
        path(folder),width(w),height(h) {
        DXGI_SWAP_CHAIN_DESC sc={};
        sc.BufferDesc.Width=w; sc.BufferDesc.Height=h;
        sc.BufferDesc.Format=DXGI_FORMAT_R8G8B8A8_UNORM;
        sc.SampleDesc.Count=1; sc.BufferUsage=DXGI_USAGE_RENDER_TARGET_OUTPUT;
        sc.BufferCount=2; sc.OutputWindow=window; sc.Windowed=TRUE;
        sc.SwapEffect=DXGI_SWAP_EFFECT_DISCARD;
        D3D_FEATURE_LEVEL level=D3D_FEATURE_LEVEL_11_0;
        checked(D3D11CreateDeviceAndSwapChain(nullptr,test?D3D_DRIVER_TYPE_WARP:D3D_DRIVER_TYPE_HARDWARE,
            nullptr,0,&level,1,D3D11_SDK_VERSION,&sc,&swap,&device,nullptr,&ctx),"Direct3D 11");
        createTargets();
        ComPtr<IWICImagingFactory> factory;
        checked(CoCreateInstance(CLSID_WICImagingFactory,nullptr,CLSCTX_INPROC_SERVER,
            IID_PPV_ARGS(&factory)),"Windows Imaging Component");
        loadImage(factory.Get(),L"eye.png",0);
        loadImage(factory.Get(),L"shut.png",1);
        loadImage(factory.Get(),L"moor.png",2);
        loadImage(factory.Get(),L"clear.png",3);
        auto vs=[&](const char* name,ID3D11VertexShader** target) {
            auto b=compile(name,"vs_5_0");
            checked(device->CreateVertexShader(b->GetBufferPointer(),b->GetBufferSize(),nullptr,target),name);
        };
        auto ps=[&](const char* name,ID3D11PixelShader** target) {
            auto b=compile(name,"ps_5_0");
            checked(device->CreatePixelShader(b->GetBufferPointer(),b->GetBufferSize(),nullptr,target),name);
        };
        vs("surface",&surface); vs("screen",&screen);
        ps("tissue",&tissue); ps("finish",&finish);
        D3D11_SAMPLER_DESC sd={};
        sd.Filter=D3D11_FILTER_MIN_MAG_MIP_LINEAR;
        sd.AddressU=sd.AddressV=sd.AddressW=D3D11_TEXTURE_ADDRESS_CLAMP;
        sd.MaxLOD=D3D11_FLOAT32_MAX; sd.MaxAnisotropy=1; sd.ComparisonFunc=D3D11_COMPARISON_NEVER;
        checked(device->CreateSamplerState(&sd,&sampler),"Sampler");
        D3D11_RASTERIZER_DESC rd={};
        rd.FillMode=D3D11_FILL_SOLID; rd.CullMode=D3D11_CULL_NONE; rd.DepthClipEnable=TRUE;
        checked(device->CreateRasterizerState(&rd,&raster),"Rasterizer");
        D3D11_BUFFER_DESC bd={};
        bd.BindFlags=D3D11_BIND_CONSTANT_BUFFER; bd.ByteWidth=sizeof(Uniforms);
        checked(device->CreateBuffer(&bd,nullptr,&frame),"Frame constants");
        std::vector<UINT> ii;
        for(UINT y=0;y<112;y++) for(UINT x=0;x<280;x++)
            for(UINT i:{0u,1u,281u,1u,282u,281u}) ii.push_back(y*281+x+i);
        count=(UINT)ii.size();
        bd.BindFlags=D3D11_BIND_INDEX_BUFFER; bd.ByteWidth=count*sizeof(UINT);
        D3D11_SUBRESOURCE_DATA init={ii.data(),0,0};
        checked(device->CreateBuffer(&bd,&init,&indices),"Eye grid");
    }
    void draw(float t,const Gaze& g,bool present=true) {
        Uniforms u={t,float(width),float(height),g.weight,g.x.angle,g.y.angle,0,0};
        ctx->UpdateSubresource(frame.Get(),0,nullptr,&u,0,0);
        D3D11_VIEWPORT vp={0,0,float(width),float(height),0,1};
        ctx->RSSetViewports(1,&vp); ctx->RSSetState(raster.Get());
        ctx->VSSetConstantBuffers(0,1,frame.GetAddressOf());
        ctx->PSSetConstantBuffers(0,1,frame.GetAddressOf());
        ctx->VSSetSamplers(0,1,sampler.GetAddressOf());
        ctx->PSSetSamplers(0,1,sampler.GetAddressOf());
        ID3D11ShaderResourceView* textures[]={images[0].Get(),images[1].Get(),images[2].Get(),images[3].Get(),nullptr};
        ctx->PSSetShaderResources(0,5,textures);
        ctx->VSSetShaderResources(1,1,&textures[1]);
        ctx->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
        ctx->IASetIndexBuffer(indices.Get(),DXGI_FORMAT_R32_UINT,0);
        ctx->OMSetRenderTargets(1,layer.GetAddressOf(),depth.Get());
        const float black[4]={0,0,0,1};
        ctx->ClearRenderTargetView(layer.Get(),black);
        ctx->ClearDepthStencilView(depth.Get(),D3D11_CLEAR_DEPTH,1,0);
        ctx->VSSetShader(surface.Get(),nullptr,0); ctx->PSSetShader(tissue.Get(),nullptr,0);
        ctx->DrawIndexedInstanced(count,3,0,0,0);
        ctx->OMSetRenderTargets(1,output.GetAddressOf(),nullptr);
        ctx->GenerateMips(composite.Get());
        ctx->PSSetShaderResources(4,1,composite.GetAddressOf());
        ctx->VSSetShader(screen.Get(),nullptr,0); ctx->PSSetShader(finish.Get(),nullptr,0);
        ctx->Draw(3,0);
        if(present) checked(swap->Present(1,0),"Present");
    }
    // Read back the darkest column through the iris on the software test device.
    int slit(float offset) {
        Gaze g; g.x.angle=offset;
        draw(1,g,false);
        D3D11_TEXTURE2D_DESC d; back->GetDesc(&d);
        d.BindFlags=0; d.Usage=D3D11_USAGE_STAGING; d.CPUAccessFlags=D3D11_CPU_ACCESS_READ;
        d.MiscFlags=0;
        ComPtr<ID3D11Texture2D> cpu;
        checked(device->CreateTexture2D(&d,nullptr,&cpu),"Readback");
        ctx->CopyResource(cpu.Get(),back.Get());
        D3D11_MAPPED_SUBRESOURCE m;
        checked(ctx->Map(cpu.Get(),0,D3D11_MAP_READ,0,&m),"Map test frame");
        int best=0,mid=0,n=0;
        auto row=(BYTE*)m.pData+m.RowPitch*(height*438/941);
        for(int x=width/3;x<2*width/3;x++) {
            n=row[4*x]<43?n+1:0;
            if(n>best) {best=n; mid=x-n/2;}
        }
        ctx->Unmap(cpu.Get(),0);
        if(best<width/40 || best>width/7) throw std::runtime_error("Unexpected slit width");
        return mid;
    }
};
