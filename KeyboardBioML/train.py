import torch
import torch.nn as nn
import torch.optim as optim
from torch.utils.data import DataLoader, Dataset
from model import KeyboardBioNet

# Dummy dataset for Triplet Loss
# In production, this data should be fetched from Supabase using the requests library.
class TripletKeystrokeDataset(Dataset):
    def __init__(self, num_samples=1000):
        self.num_samples = num_samples
        # Dummy data: Anchors, Positives, Negatives (each with 60 features)
        self.anchors = torch.randn(num_samples, 60)
        # Positives are similar to anchors
        self.positives = self.anchors + torch.randn(num_samples, 60) * 0.1
        # Negatives are different
        self.negatives = torch.randn(num_samples, 60)
        
    def __len__(self):
        return self.num_samples
    
    def __getitem__(self, idx):
        return self.anchors[idx], self.positives[idx], self.negatives[idx]

def train_siamese_network():
    model = KeyboardBioNet(input_dim=60, hidden_dim=64, embed_dim=32)
    criterion = nn.TripletMarginLoss(margin=1.0, p=2, eps=1e-7)
    optimizer = optim.Adam(model.parameters(), lr=0.001)
    
    dataset = TripletKeystrokeDataset(num_samples=5000)
    dataloader = DataLoader(dataset, batch_size=64, shuffle=True)
    
    print("Starting Triplet Loss Training...")
    
    epochs = 10
    for epoch in range(epochs):
        epoch_loss = 0.0
        for anchor, positive, negative in dataloader:
            optimizer.zero_grad()
            
            embed_a = model(anchor)
            embed_p = model(positive)
            embed_n = model(negative)
            
            loss = criterion(embed_a, embed_p, embed_n)
            loss.backward()
            optimizer.step()
            
            epoch_loss += loss.item()
            
        print(f"Epoch {epoch+1}/{epochs}, Loss: {epoch_loss/len(dataloader):.4f}")
        
    print("Training Complete. Model is ready for CoreML export.")
    torch.save(model.state_dict(), "siamese_model.pth")

if __name__ == "__main__":
    train_siamese_network()
